-- ==============================================================================================
-- Script: 12_AddGestorTitularCentrosCusto.sql
-- Objetivo: Adicionar coluna GestorTitularId na tabela CentrosCusto, migrar os titulares atuais,
--           garantir permissão de acesso ao perfil "Gestor" e unificar perfis legados
--           ("Gestor Titular", "Gestor Substituto", "Gestor Sem Setor") para "Gestor".
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

-- 1. Adicionar coluna GestorTitularId na tabela CentrosCusto
IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.COLUMNS 
    WHERE TABLE_NAME = 'CentrosCusto' AND COLUMN_NAME = 'GestorTitularId'
)
BEGIN
    ALTER TABLE [dbo].[CentrosCusto] 
    ADD [GestorTitularId] INT NULL;

    ALTER TABLE [dbo].[CentrosCusto] 
    ADD CONSTRAINT [FK_CentrosCusto_Usuarios_GestorTitularId] 
    FOREIGN KEY ([GestorTitularId]) REFERENCES [dbo].[Usuarios] ([Id]) ON DELETE NO ACTION;

    PRINT 'Coluna [GestorTitularId] adicionada com sucesso à tabela CentrosCusto.';
END
ELSE
BEGIN
    PRINT 'Coluna [GestorTitularId] já existe na tabela CentrosCusto.';
END;
GO

-- 2. Criar índice para GestorTitularId
IF NOT EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_CentrosCusto_GestorTitularId' AND object_id = OBJECT_ID('dbo.CentrosCusto'))
BEGIN
    CREATE NONCLUSTERED INDEX [IX_CentrosCusto_GestorTitularId] 
    ON [dbo].[CentrosCusto] ([GestorTitularId]);

    PRINT 'Índice [IX_CentrosCusto_GestorTitularId] criado com sucesso.';
END;
GO

-- 3. Preencher GestorTitularId em CentrosCusto com os titulares atuais
;WITH TitularesAtuais AS (
    SELECT 
        u.CentroCustoId,
        u.Id as UsuarioId,
        ROW_NUMBER() OVER(
            PARTITION BY u.CentroCustoId 
            ORDER BY 
                CASE u.Perfil 
                    WHEN 'Gestor Central Ateste' THEN 1 
                    WHEN 'Gestor Titular' THEN 2 
                    ELSE 3 
                END,
                u.Id ASC
        ) as rn
    FROM [dbo].[Usuarios] u
    WHERE u.CentroCustoId IS NOT NULL 
      AND u.Ativo = 1 
      AND u.IsTeste = 0
      AND u.Perfil IN ('Gestor Central Ateste', 'Gestor Titular')
)
UPDATE cc
SET cc.GestorTitularId = ta.UsuarioId
FROM [dbo].[CentrosCusto] cc
INNER JOIN TitularesAtuais ta ON ta.CentroCustoId = cc.Id AND ta.rn = 1
WHERE cc.GestorTitularId IS NULL;

PRINT 'Gestores Titulares preenchidos na tabela CentrosCusto. Linhas afetadas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));
GO

-- 4. Garantir permissão de acesso para o perfil unificado "Gestor" em PerfisRecurso
IF EXISTS (SELECT * FROM [dbo].[Recursos] WHERE Chave = 'AnalisarViagens')
BEGIN
    DECLARE @recAnalisarId INT = (SELECT Id FROM [dbo].[Recursos] WHERE Chave = 'AnalisarViagens');
    IF NOT EXISTS (SELECT * FROM [dbo].[PerfisRecurso] WHERE Perfil = 'Gestor' AND RecursoId = @recAnalisarId)
    BEGIN
        INSERT INTO [dbo].[PerfisRecurso] (Perfil, RecursoId) VALUES ('Gestor', @recAnalisarId);
        PRINT 'Permissão [AnalisarViagens] adicionada para o perfil [Gestor].';
    END;
END;
GO

-- 5. Unificar os perfis de usuário ("Gestor Titular", "Gestor Substituto", "Gestor Sem Setor") para "Gestor"
UPDATE [dbo].[Usuarios]
SET Perfil = 'Gestor'
WHERE Perfil IN ('Gestor Titular', 'Gestor Substituto', 'Gestor Sem Setor');

PRINT 'Perfis legados unificados para [Gestor]. Total de usuários atualizados: ' + CAST(@@ROWCOUNT AS VARCHAR(10));
GO
