-- ==============================================================================================
-- Script: 15_Update_CentroCusto_COMED_para_COGEA.sql
-- Objetivo: Migrar/renomear o Centro de Custo COMED/DAS para COGEA/DAS, garantindo que todas
--           as viagens, colaboradores e gestores sejam preservados e transferidos sem perda.
--           Trata tanto o caso em que COGEA/DAS foi previamente criado vazio na produção,
--           quanto o caso em que ele ainda não existe.
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

BEGIN TRANSACTION;

BEGIN TRY
    DECLARE @IdAntigo INT = (SELECT Id FROM [dbo].[CentrosCusto] WHERE [Nome] = 'COMED/DAS');
    DECLARE @IdNovo INT = (SELECT Id FROM [dbo].[CentrosCusto] WHERE [Nome] = 'COGEA/DAS');

    IF @IdAntigo IS NULL
    BEGIN
        PRINT 'AVISO: O Centro de Custo [COMED/DAS] não foi encontrado. Nenhuma ação necessária.';
        COMMIT TRANSACTION;
        RETURN;
    END;

    -- CENÁRIO 1: COGEA/DAS já existe no banco (ex: criado vazio manualmente na produção)
    IF @IdNovo IS NOT NULL
    BEGIN
        PRINT 'Detectado: [COGEA/DAS] já existe no banco com Id ' + CAST(@IdNovo AS VARCHAR(10)) + '.';
        PRINT 'Migrando dados de [COMED/DAS] (Id ' + CAST(@IdAntigo AS VARCHAR(10)) + ') para [COGEA/DAS] (Id ' + CAST(@IdNovo AS VARCHAR(10)) + ')...';

        -- 1. Transferir viagens
        UPDATE [dbo].[Viagens] 
        SET [CentroCustoId] = @IdNovo 
        WHERE [CentroCustoId] = @IdAntigo;
        PRINT '- Viagens transferidas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

        -- 2. Transferir colaboradores
        UPDATE [dbo].[Colaboradores] 
        SET [CentroCustoId] = @IdNovo 
        WHERE [CentroCustoId] = @IdAntigo;
        PRINT '- Colaboradores transferidos: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

        -- 3. Transferir gestores vinculados
        UPDATE [dbo].[Usuarios] 
        SET [CentroCustoId] = @IdNovo 
        WHERE [CentroCustoId] = @IdAntigo;
        PRINT '- Usuários/Gestores vinculados transferidos: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

        -- 4. Transferir conferências mensais (evitando duplicidades de Ano + Mes)
        DELETE cmNovo
        FROM [dbo].[ConferenciasMensais] cmNovo
        WHERE cmNovo.[CentroCustoId] = @IdNovo
          AND EXISTS (
              SELECT 1 FROM [dbo].[ConferenciasMensais] cmAntigo
              WHERE cmAntigo.[CentroCustoId] = @IdAntigo
                AND cmAntigo.[Ano] = cmNovo.[Ano]
                AND cmAntigo.[Mes] = cmNovo.[Mes]
          );

        UPDATE [dbo].[ConferenciasMensais] 
        SET [CentroCustoId] = @IdNovo 
        WHERE [CentroCustoId] = @IdAntigo;
        PRINT '- Conferências mensais transferidas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

        -- 5. Transferir encerramentos de centro de custo (se a tabela existir, evitando duplicidade de Ano + Mes)
        IF EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_NAME = 'EncerramentosCentrosCusto')
        BEGIN
            DELETE eccNovo
            FROM [dbo].[EncerramentosCentrosCusto] eccNovo
            WHERE eccNovo.[CentroCustoId] = @IdNovo
              AND EXISTS (
                  SELECT 1 FROM [dbo].[EncerramentosCentrosCusto] eccAntigo
                  WHERE eccAntigo.[CentroCustoId] = @IdAntigo
                    AND eccAntigo.[Ano] = eccNovo.[Ano]
                    AND eccAntigo.[Mes] = eccNovo.[Mes]
              );

            UPDATE [dbo].[EncerramentosCentrosCusto] 
            SET [CentroCustoId] = @IdNovo 
            WHERE [CentroCustoId] = @IdAntigo;
            PRINT '- Encerramentos de centro de custo transferidos: ' + CAST(@@ROWCOUNT AS VARCHAR(10));
        END;

        -- 6. Transferir permissões de visualização (se a tabela existir)
        IF EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_NAME = 'UsuariosCentrosCustoVisualizacao')
        BEGIN
            DELETE FROM [dbo].[UsuariosCentrosCustoVisualizacao]
            WHERE [CentroCustoId] = @IdAntigo
              AND [UsuarioId] IN (SELECT [UsuarioId] FROM [dbo].[UsuariosCentrosCustoVisualizacao] WHERE [CentroCustoId] = @IdNovo);

            UPDATE [dbo].[UsuariosCentrosCustoVisualizacao] 
            SET [CentroCustoId] = @IdNovo 
            WHERE [CentroCustoId] = @IdAntigo;
            PRINT '- Permissões de visualização transferidas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));
        END;

        -- 7. Copiar GestorTitularId de COMED/DAS para COGEA/DAS (se a coluna existir)
        IF EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'CentrosCusto' AND COLUMN_NAME = 'GestorTitularId')
        BEGIN
            UPDATE cNovo
            SET cNovo.[GestorTitularId] = cAntigo.[GestorTitularId]
            FROM [dbo].[CentrosCusto] cNovo
            CROSS JOIN [dbo].[CentrosCusto] cAntigo
            WHERE cNovo.[Id] = @IdNovo
              AND cAntigo.[Id] = @IdAntigo
              AND cNovo.[GestorTitularId] IS NULL;
            PRINT '- Gestor titular sincronizado com sucesso.';
        END;

        -- 8. Excluir o centro de custo COMED/DAS agora vazio
        DELETE FROM [dbo].[CentrosCusto] 
        WHERE [Id] = @IdAntigo;
        PRINT '- Centro de Custo antigo [COMED/DAS] excluído com sucesso após migração completa.';
    END
    -- CENÁRIO 2: COGEA/DAS ainda não existe no banco (renomeia in-place preservando o mesmo Id)
    ELSE
    BEGIN
        UPDATE [dbo].[CentrosCusto]
        SET [Nome] = 'COGEA/DAS'
        WHERE [Id] = @IdAntigo;

        PRINT 'Centro de Custo [COMED/DAS] renomeado com sucesso para [COGEA/DAS] (Id ' + CAST(@IdAntigo AS VARCHAR(10)) + ').';
        PRINT 'Todas as viagens, colaboradores e gestores foram preservados automaticamente via integridade referencial.';
    END;

    COMMIT TRANSACTION;
    PRINT 'Transação confirmada com sucesso.';
END TRY
BEGIN CATCH
    ROLLBACK TRANSACTION;
    PRINT 'ERRO durante a execução da atualização. Transação revertida: ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO
