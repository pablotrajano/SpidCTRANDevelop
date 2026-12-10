-- ==============================================================================================
-- Script: 14_AddUsuariosCentrosCustoVisualizacao.sql
-- Objetivo: Criar a tabela UsuariosCentrosCustoVisualizacao para permitir que gestores tenham
--           permissão de acompanhamento (modo somente leitura) em centros de custo adicionais.
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

IF NOT EXISTS (
    SELECT * FROM INFORMATION_SCHEMA.TABLES 
    WHERE TABLE_NAME = 'UsuariosCentrosCustoVisualizacao'
)
BEGIN
    CREATE TABLE [dbo].[UsuariosCentrosCustoVisualizacao] (
        [Id] INT IDENTITY(1,1) NOT NULL,
        [UsuarioId] INT NOT NULL,
        [CentroCustoId] INT NOT NULL,
        [DataConcessao] DATETIME2 NOT NULL CONSTRAINT [DF_UsuariosCentrosCustoVisualizacao_DataConcessao] DEFAULT SYSUTCDATETIME(),

        CONSTRAINT [PK_UsuariosCentrosCustoVisualizacao] PRIMARY KEY CLUSTERED ([Id] ASC),
        CONSTRAINT [FK_UsuariosCentrosCustoVisualizacao_Usuarios] FOREIGN KEY ([UsuarioId]) 
            REFERENCES [dbo].[Usuarios] ([Id]) ON DELETE CASCADE,
        CONSTRAINT [FK_UsuariosCentrosCustoVisualizacao_CentrosCusto] FOREIGN KEY ([CentroCustoId]) 
            REFERENCES [dbo].[CentrosCusto] ([Id]) ON DELETE CASCADE
    );

    PRINT 'Tabela [UsuariosCentrosCustoVisualizacao] criada com sucesso.';
END
ELSE
BEGIN
    PRINT 'Tabela [UsuariosCentrosCustoVisualizacao] já existe no banco de dados.';
END;
GO

-- Índice único para garantir que um usuário não seja vinculado em duplicidade ao mesmo centro de custo
IF NOT EXISTS (
    SELECT * FROM sys.indexes 
    WHERE name = 'IX_UsuariosCentrosCustoVisualizacao_UsuarioId_CentroCustoId' 
      AND object_id = OBJECT_ID('dbo.UsuariosCentrosCustoVisualizacao')
)
BEGIN
    CREATE UNIQUE NONCLUSTERED INDEX [IX_UsuariosCentrosCustoVisualizacao_UsuarioId_CentroCustoId] 
    ON [dbo].[UsuariosCentrosCustoVisualizacao] ([UsuarioId], [CentroCustoId]);

    PRINT 'Índice único [IX_UsuariosCentrosCustoVisualizacao_UsuarioId_CentroCustoId] criado com sucesso.';
END;
GO

-- Índice para acelerar consultas reversas por CentroCustoId
IF NOT EXISTS (
    SELECT * FROM sys.indexes 
    WHERE name = 'IX_UsuariosCentrosCustoVisualizacao_CentroCustoId' 
      AND object_id = OBJECT_ID('dbo.UsuariosCentrosCustoVisualizacao')
)
BEGIN
    CREATE NONCLUSTERED INDEX [IX_UsuariosCentrosCustoVisualizacao_CentroCustoId] 
    ON [dbo].[UsuariosCentrosCustoVisualizacao] ([CentroCustoId]);

    PRINT 'Índice [IX_UsuariosCentrosCustoVisualizacao_CentroCustoId] criado com sucesso.';
END;
GO
