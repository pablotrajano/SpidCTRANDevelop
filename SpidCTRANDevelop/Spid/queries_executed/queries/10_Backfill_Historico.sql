-- ==============================================================================================
-- Script: 10_Backfill_Historico.sql
-- Objetivo: Preenchimento e correção do histórico de atestes:
--           1. Atribuir o gestor conferente às viagens com status conferido.
--           2. Eliminar confirmações fantasmas geradas por múltiplos cliques em segundos.
--           3. Recalcular as métricas reais POR LOTE INCREMENTAL (OK, Contestadas e Outro Gestor)
--              na tabela ConferenciasMensais respeitando os intervalos exatos entre atestes.
-- Ambiente: Produção / Homologação / Desenvolvimento
-- ==============================================================================================

BEGIN TRANSACTION;

-- PARTE 1: Atribuir o usuário que confirmou o mês como o conferente das viagens daquele mês
UPDATE v
SET v.ConferidoPorUsuarioId = c.UsuarioId
FROM [Viagens] v
INNER JOIN [ConferenciasMensais] c ON v.CentroCustoId = c.CentroCustoId
    AND YEAR(v.DataViagem) = c.Ano
    AND MONTH(v.DataViagem) = c.Mes
WHERE v.StatusConferenciaGestor IN ('OK', 'Contestada', 'Considerado')
  AND v.ConferidoPorUsuarioId IS NULL;

PRINT 'Passo 1 concluído: Viagens vinculadas ao conferente histórico.';

-- PARTE 2: Eliminar confirmações fantasmas duplicadas (cliques repetidos em segundos com 0 viagens novas)
;WITH ConfComOrdem AS (
    SELECT 
        cm.Id,
        cm.CentroCustoId,
        cm.Ano,
        cm.Mes,
        cm.DataConfirmacao,
        LAG(cm.DataConfirmacao) OVER(
            PARTITION BY cm.CentroCustoId, cm.Ano, cm.Mes 
            ORDER BY cm.DataConfirmacao
        ) as DataConfirmacaoAnterior
    FROM ConferenciasMensais cm
),
ConfComContagem AS (
    SELECT 
        co.Id,
        co.CentroCustoId,
        co.Ano,
        co.Mes,
        co.DataConfirmacao,
        (
            SELECT COUNT(*)
            FROM Viagens v
            WHERE v.CentroCustoId = co.CentroCustoId
              AND v.DataViagem >= DATEFROMPARTS(co.Ano, co.Mes, 1)
              AND v.DataViagem < DATEADD(month, 1, DATEFROMPARTS(co.Ano, co.Mes, 1))
              AND v.StatusConferenciaGestor IN ('OK', 'Considerado', 'Contestada')
              AND co.DataConfirmacaoAnterior IS NOT NULL
              AND v.DataConferencia > co.DataConfirmacaoAnterior 
              AND v.DataConferencia <= co.DataConfirmacao
        ) as QtdViagensLote
    FROM ConfComOrdem co
    WHERE co.DataConfirmacaoAnterior IS NOT NULL
)
DELETE cm
FROM ConferenciasMensais cm
INNER JOIN ConfComContagem d ON cm.Id = d.Id
WHERE d.QtdViagensLote = 0;

PRINT 'Passo 2 concluído: Confirmações fantasmas duplicadas removidas. Linhas afetadas: ' + CAST(@@ROWCOUNT AS VARCHAR(10));

-- PARTE 3: Recalcular as métricas reais POR LOTE INCREMENTAL para todas as conferências
;WITH ConfComOrdem AS (
    SELECT 
        cm.Id,
        cm.CentroCustoId,
        cm.Ano,
        cm.Mes,
        cm.UsuarioId,
        cm.DataConfirmacao,
        LAG(cm.DataConfirmacao) OVER(
            PARTITION BY cm.CentroCustoId, cm.Ano, cm.Mes 
            ORDER BY cm.DataConfirmacao
        ) as DataConfirmacaoAnterior
    FROM ConferenciasMensais cm
),
MetricasLote AS (
    SELECT 
        co.Id,
        -- Viagens OK do lote
        (
            SELECT COUNT(*)
            FROM Viagens v
            WHERE v.CentroCustoId = co.CentroCustoId
              AND v.DataViagem >= DATEFROMPARTS(co.Ano, co.Mes, 1)
              AND v.DataViagem < DATEADD(month, 1, DATEFROMPARTS(co.Ano, co.Mes, 1))
              AND v.StatusConferenciaGestor IN ('OK', 'Considerado')
              AND (
                  (co.DataConfirmacaoAnterior IS NULL AND (v.DataConferencia IS NULL OR v.DataConferencia <= co.DataConfirmacao))
                  OR
                  (co.DataConfirmacaoAnterior IS NOT NULL AND v.DataConferencia > co.DataConfirmacaoAnterior AND v.DataConferencia <= co.DataConfirmacao)
              )
        ) as NovaQtdOk,
        -- Viagens Contestadas do lote
        (
            SELECT COUNT(*)
            FROM Viagens v
            WHERE v.CentroCustoId = co.CentroCustoId
              AND v.DataViagem >= DATEFROMPARTS(co.Ano, co.Mes, 1)
              AND v.DataViagem < DATEADD(month, 1, DATEFROMPARTS(co.Ano, co.Mes, 1))
              AND v.StatusConferenciaGestor = 'Contestada'
              AND (
                  (co.DataConfirmacaoAnterior IS NULL AND (v.DataConferencia IS NULL OR v.DataConferencia <= co.DataConfirmacao))
                  OR
                  (co.DataConfirmacaoAnterior IS NOT NULL AND v.DataConferencia > co.DataConfirmacaoAnterior AND v.DataConferencia <= co.DataConfirmacao)
              )
        ) as NovaQtdContestadas,
        -- Viagens de Outro Gestor do lote
        (
            SELECT COUNT(*)
            FROM Viagens v
            INNER JOIN Colaboradores col ON v.ColaboradorId = col.Id
            WHERE v.CentroCustoId = co.CentroCustoId
              AND v.DataViagem >= DATEFROMPARTS(co.Ano, co.Mes, 1)
              AND v.DataViagem < DATEADD(month, 1, DATEFROMPARTS(co.Ano, co.Mes, 1))
              AND v.StatusConferenciaGestor IN ('OK', 'Considerado', 'Contestada')
              AND (
                  (co.DataConfirmacaoAnterior IS NULL AND (v.DataConferencia IS NULL OR v.DataConferencia <= co.DataConfirmacao))
                  OR
                  (co.DataConfirmacaoAnterior IS NOT NULL AND v.DataConferencia > co.DataConfirmacaoAnterior AND v.DataConferencia <= co.DataConfirmacao)
              )
              AND col.Cpf IN (
                  SELECT gestor.Cpf 
                  FROM Usuarios gestor 
                  WHERE gestor.CentroCustoId = co.CentroCustoId 
                    AND gestor.Ativo = 1 
                    AND gestor.IsTeste = 0 
                    AND gestor.Id <> co.UsuarioId
              )
        ) as NovaQtdOutroGestor
    FROM ConfComOrdem co
)
UPDATE cm
SET 
    cm.QtdViagensOk = m.NovaQtdOk,
    cm.QtdViagensContestadas = m.NovaQtdContestadas,
    cm.QtdViagensOutroGestor = m.NovaQtdOutroGestor
FROM ConferenciasMensais cm
INNER JOIN MetricasLote m ON cm.Id = m.Id;

PRINT 'Passo 3 concluído: Métricas de conferência recalculadas por lote incremental com sucesso.';

COMMIT TRANSACTION;
