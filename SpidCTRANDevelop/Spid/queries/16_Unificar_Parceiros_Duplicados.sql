-- ==============================================================================================
-- Script: 16_Unificar_Parceiros_Duplicados.sql
-- Objetivo: Unificar parceiros duplicados por diferença de capitalização ou alias
--           (ex: "uber" -> "Uber", "vip" -> "Vip", "wappaStuo" -> "WappaStuo",
--           "noveNovePop" -> "99 App"), reapontando todas as viagens para o registro canônico,
--           removendo os duplicados e criando índice único em Parceiros.Nome.
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

SET XACT_ABORT ON;

BEGIN TRANSACTION;

BEGIN TRY
    -- 1. Limpar espaços nas extremidades dos nomes existentes
    UPDATE [dbo].[Parceiros]
    SET [Nome] = LTRIM(RTRIM([Nome]))
    WHERE [Nome] <> LTRIM(RTRIM([Nome]));

    -- 2. Mapear cada parceiro ao seu nome canônico oficial
    DECLARE @Mapa TABLE (
        Id INT PRIMARY KEY,
        NomeAtual NVARCHAR(200) NOT NULL,
        NomeCanonico NVARCHAR(150) NOT NULL
    );

    INSERT INTO @Mapa (Id, NomeAtual, NomeCanonico)
    SELECT
        p.Id,
        p.Nome,
        CASE LOWER(p.Nome)
            WHEN 'uber'        THEN 'Uber'
            WHEN 'vip'         THEN 'Vip'
            WHEN 'wappastuo'   THEN 'WappaStuo'
            WHEN 'wappa'       THEN 'WappaStuo'
            WHEN '99 app'      THEN '99 App'
            WHEN '99pop'       THEN '99 App'
            WHEN '99'          THEN '99 App'
            WHEN 'novenovepop' THEN '99 App'
            ELSE p.Nome
        END
    FROM [dbo].[Parceiros] p;

    -- 3. Definir o registro canônico (vencedor) para cada NomeCanonico
    --    Prioriza o registro que já possui exatamente o NomeCanonico (comparação case-sensitive),
    --    e em caso de empate, mantém o menor Id.
    DECLARE @Vencedores TABLE (
        NomeCanonico NVARCHAR(150) PRIMARY KEY,
        IdCanonico INT NOT NULL
    );

    ;WITH Ranking AS (
        SELECT
            m.Id,
            m.NomeCanonico,
            ROW_NUMBER() OVER (
                PARTITION BY LOWER(m.NomeCanonico)
                ORDER BY
                    CASE WHEN CAST(m.NomeAtual AS VARBINARY(400)) = CAST(m.NomeCanonico AS VARBINARY(400)) THEN 0 ELSE 1 END,
                    m.Id ASC
            ) AS rn
        FROM @Mapa m
    )
    INSERT INTO @Vencedores (NomeCanonico, IdCanonico)
    SELECT NomeCanonico, Id
    FROM Ranking
    WHERE rn = 1;

    -- 4. Reapontar viagens dos parceiros duplicados para o Id canônico correspondente
    UPDATE v
    SET v.[ParceiroViagemId] = ven.IdCanonico
    FROM [dbo].[Viagens] v
    INNER JOIN @Mapa m ON m.Id = v.[ParceiroViagemId]
    INNER JOIN @Vencedores ven ON LOWER(ven.NomeCanonico) = LOWER(m.NomeCanonico)
    WHERE v.[ParceiroViagemId] <> ven.IdCanonico;

    PRINT 'Viagens reapontadas para os parceiros canônicos: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

    -- 5. Remover os registros duplicados da tabela Parceiros
    DELETE p
    FROM [dbo].[Parceiros] p
    INNER JOIN @Mapa m ON m.Id = p.Id
    INNER JOIN @Vencedores ven ON LOWER(ven.NomeCanonico) = LOWER(m.NomeCanonico)
    WHERE p.Id <> ven.IdCanonico;

    PRINT 'Parceiros duplicados removidos: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

    -- 6. Garantir a grafia canônica oficial nos registros mantidos
    UPDATE p
    SET p.[Nome] = ven.NomeCanonico
    FROM [dbo].[Parceiros] p
    INNER JOIN @Vencedores ven ON ven.IdCanonico = p.Id
    WHERE CAST(p.[Nome] AS VARBINARY(400)) <> CAST(ven.NomeCanonico AS VARBINARY(400));

    PRINT 'Nomes de parceiros padronizados: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

    -- 7. Ajustar coluna Nome para NVARCHAR(150) para permitir índice único
    IF EXISTS (
        SELECT 1
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = 'dbo'
          AND TABLE_NAME = 'Parceiros'
          AND COLUMN_NAME = 'Nome'
          AND (CHARACTER_MAXIMUM_LENGTH = -1 OR CHARACTER_MAXIMUM_LENGTH > 150)
    )
    BEGIN
        ALTER TABLE [dbo].[Parceiros]
        ALTER COLUMN [Nome] NVARCHAR(150) NOT NULL;

        PRINT 'Coluna [Parceiros].[Nome] alterada para NVARCHAR(150) NOT NULL.';
    END;

    -- 8. Criar índice único em Parceiros.Nome (collation CI_AS impede duplicidades case-insensitive)
    IF NOT EXISTS (
        SELECT 1
        FROM sys.indexes
        WHERE name = 'IX_Parceiros_Nome'
          AND object_id = OBJECT_ID('dbo.Parceiros')
    )
    BEGIN
        EXEC(N'CREATE UNIQUE NONCLUSTERED INDEX [IX_Parceiros_Nome] ON [dbo].[Parceiros] ([Nome]);');
        PRINT 'Índice único [IX_Parceiros_Nome] criado com sucesso.';
    END
    ELSE
    BEGIN
        PRINT 'Índice único [IX_Parceiros_Nome] já existe.';
    END;

    COMMIT TRANSACTION;
    PRINT 'Unificação de parceiros concluída com sucesso.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT 'ERRO durante a unificação de parceiros. Transação revertida: ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO
