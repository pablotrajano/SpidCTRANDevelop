-- ==============================================================================================
-- Script: 11_AddEncerramentosCentrosCusto.sql
-- Objetivo: Criar a tabela EncerramentosCentrosCusto para congelar os gestores titulares
--           no encerramento mensal de cada centro de custo (Etapa 2), e realizar o backfill
--           retroativo para todos os meses que já foram encerrados no sistema.
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

BEGIN TRANSACTION;

-- 1. Criação da tabela EncerramentosCentrosCusto
IF NOT EXISTS (SELECT * FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_NAME = 'EncerramentosCentrosCusto')
BEGIN
    CREATE TABLE [dbo].[EncerramentosCentrosCusto] (
        [Id] INT IDENTITY(1,1) NOT NULL,
        [Ano] INT NOT NULL,
        [Mes] INT NOT NULL,
        [CentroCustoId] INT NOT NULL,
        [GestorTitularId] INT NULL,
        [GestorTitularNome] NVARCHAR(150) NOT NULL CONSTRAINT [DF_EncerramentosCentrosCusto_GestorTitularNome] DEFAULT (''),
        [DataGravacao] DATETIME2 NOT NULL CONSTRAINT [DF_EncerramentosCentrosCusto_DataGravacao] DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT [PK_EncerramentosCentrosCusto] PRIMARY KEY CLUSTERED ([Id] ASC),
        CONSTRAINT [FK_EncerramentosCentrosCusto_CentrosCusto] FOREIGN KEY ([CentroCustoId]) REFERENCES [dbo].[CentrosCusto] ([Id]) ON DELETE CASCADE,
        CONSTRAINT [FK_EncerramentosCentrosCusto_Usuarios] FOREIGN KEY ([GestorTitularId]) REFERENCES [dbo].[Usuarios] ([Id]) ON DELETE SET NULL
    );

    PRINT 'Tabela [EncerramentosCentrosCusto] criada com sucesso.';
END
ELSE
BEGIN
    PRINT 'Tabela [EncerramentosCentrosCusto] já existe.';
END;

-- 2. Criação do índice único composto por Ano + Mês + CentroCustoId
IF NOT EXISTS (SELECT * FROM sys.indexes WHERE name = 'IX_EncerramentosCentrosCusto_Ano_Mes_CentroCustoId' AND object_id = OBJECT_ID('dbo.EncerramentosCentrosCusto'))
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX [IX_EncerramentosCentrosCusto_Ano_Mes_CentroCustoId]
        ON [dbo].[EncerramentosCentrosCusto] ([Ano] ASC, [Mes] ASC, [CentroCustoId] ASC);

    PRINT 'Índice [IX_EncerramentosCentrosCusto_Ano_Mes_CentroCustoId] criado com sucesso.';
END;

-- 3. Backfill retroativo para todos os meses já encerrados no sistema
-- Identifica a hierarquia de gestores vigentes e prioriza quem confirmou o mês caso exista registro
;WITH GestorPrioridade AS (
    SELECT 
        u.CentroCustoId,
        u.Id as UsuarioId,
        u.Nome as UsuarioNome,
        ROW_NUMBER() OVER(
            PARTITION BY u.CentroCustoId 
            ORDER BY 
                CASE u.Perfil 
                    WHEN 'Gestor Central Ateste' THEN 1 
                    WHEN 'Gestor Titular' THEN 2 
                    WHEN 'Gestor Substituto' THEN 3 
                    ELSE 4 
                END,
                u.Id ASC
        ) as rn
    FROM [dbo].[Usuarios] u
    WHERE u.CentroCustoId IS NOT NULL 
      AND u.Ativo = 1 
      AND u.IsTeste = 0
      AND u.Perfil IN ('Gestor Central Ateste', 'Gestor Titular', 'Gestor Substituto')
)
INSERT INTO [dbo].[EncerramentosCentrosCusto] (Ano, Mes, CentroCustoId, GestorTitularId, GestorTitularNome, DataGravacao)
SELECT 
    em.Ano,
    em.Mes,
    cc.Id as CentroCustoId,
    COALESCE(uConf.Id, gp.UsuarioId) as GestorTitularId,
    COALESCE(uConf.Nome, gp.UsuarioNome, '') as GestorTitularNome,
    COALESCE(em.DataEncerramento, SYSUTCDATETIME()) as DataGravacao
FROM [dbo].[EncerramentosMensais] em
CROSS JOIN [dbo].[CentrosCusto] cc
LEFT JOIN (
    SELECT 
        cm.CentroCustoId,
        cm.Ano,
        cm.Mes,
        u.Id,
        u.Nome,
        ROW_NUMBER() OVER(PARTITION BY cm.CentroCustoId, cm.Ano, cm.Mes ORDER BY cm.DataConfirmacao DESC) as rn
    FROM [dbo].[ConferenciasMensais] cm
    INNER JOIN [dbo].[Usuarios] u ON u.Id = cm.UsuarioId
) uConf ON uConf.CentroCustoId = cc.Id AND uConf.Ano = em.Ano AND uConf.Mes = em.Mes AND uConf.rn = 1
LEFT JOIN GestorPrioridade gp ON gp.CentroCustoId = cc.Id AND gp.rn = 1
WHERE em.Encerrado = 1
  AND NOT EXISTS (
      SELECT 1 FROM [dbo].[EncerramentosCentrosCusto] ecc 
      WHERE ecc.Ano = em.Ano AND ecc.Mes = em.Mes AND ecc.CentroCustoId = cc.Id
  );

PRINT 'Backfill de snapshots históricos executado com sucesso. Total de linhas inseridas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

COMMIT TRANSACTION;
