-- ==============================================================================================
-- Script: 13_Insert_Novos_CentrosCusto_SIMOF_DELEG.sql
-- Objetivo: Inserir novos Centros de Custo (SIMOF/COHAB e DELEG/DEPOL)
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

BEGIN TRANSACTION;

-- 1. Inserir SIMOF/COHAB caso não exista
IF NOT EXISTS (SELECT 1 FROM [dbo].[CentrosCusto] WHERE [Nome] = 'SIMOF/COHAB')
BEGIN
    INSERT INTO [dbo].[CentrosCusto] ([Nome]) 
    VALUES ('SIMOF/COHAB');

    PRINT 'Centro de Custo [SIMOF/COHAB] criado com sucesso.';
END
ELSE
BEGIN
    PRINT 'Centro de Custo [SIMOF/COHAB] já existe no banco.';
END;

-- 2. Inserir DELEG/DEPOL caso não exista
IF NOT EXISTS (SELECT 1 FROM [dbo].[CentrosCusto] WHERE [Nome] = 'DELEG/DEPOL')
BEGIN
    INSERT INTO [dbo].[CentrosCusto] ([Nome]) 
    VALUES ('DELEG/DEPOL');

    PRINT 'Centro de Custo [DELEG/DEPOL] criado com sucesso.';
END
ELSE
BEGIN
    PRINT 'Centro de Custo [DELEG/DEPOL] já existe no banco.';
END;

COMMIT TRANSACTION;
