-- ============================================================================
-- Consultas analíticas de inadimplência de crédito
-- ----------------------------------------------------------------------------
-- Base: tabela `contratos`, carregada a partir de
--       dados/contratos_sinteticos.csv (dados 100% SINTÉTICOS, gerados apenas
--       para demonstração; nenhum dado real de cliente é utilizado).
--
-- Colunas esperadas:
--   contrato_id       VARCHAR  -- identificador do contrato
--   data_contratacao  DATE     -- data de contratação
--   produto           VARCHAR  -- ex.: 'Cartão de Crédito'
--   valor             NUMERIC  -- valor contratado (R$)
--   faixa_renda       VARCHAR  -- ex.: 'R$ 3 mil a R$ 6 mil'
--   score             INTEGER  -- score de crédito (300 a 950)
--   dias_atraso       INTEGER  -- dias de atraso na data de referência
--   status            VARCHAR  -- 'Adimplente', 'Inadimplente' ou 'Renegociado'
--   valor_recuperado  NUMERIC  -- valor já recuperado do contrato (R$)
--
-- Definição adotada em todo o projeto: contrato inadimplente é aquele com
-- mais de 30 dias de atraso (dias_atraso > 30).
--
-- Sintaxe compatível com PostgreSQL (DATE_TRUNC, FILTER, window functions).
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1) Taxa de inadimplência por faixa de score
--    Mostra como o risco cai conforme o score sobe. A coluna de participação
--    usa SUM() OVER () para comparar cada faixa com o total da carteira.
-- ----------------------------------------------------------------------------
WITH contratos_classificados AS (
    SELECT
        *,
        CASE
            WHEN score < 500 THEN 'Abaixo de 500'
            WHEN score < 650 THEN '500 a 649'
            WHEN score < 750 THEN '650 a 749'
            ELSE '750 ou mais'
        END AS faixa_score,
        CASE WHEN dias_atraso > 30 THEN 1 ELSE 0 END AS flag_inadimplente
    FROM contratos
),
resumo_por_faixa AS (
    SELECT
        faixa_score,
        COUNT(*)                                   AS total_contratos,
        SUM(flag_inadimplente)                     AS contratos_inadimplentes,
        AVG(flag_inadimplente::NUMERIC)            AS taxa_inadimplencia,
        AVG(valor)                                 AS ticket_medio,
        SUM(valor)                                 AS valor_carteira
    FROM contratos_classificados
    GROUP BY faixa_score
)
SELECT
    faixa_score,
    total_contratos,
    contratos_inadimplentes,
    ROUND(taxa_inadimplencia * 100, 1)             AS taxa_inadimplencia_pct,
    ROUND(ticket_medio, 2)                         AS ticket_medio,
    -- Participação da faixa no valor total da carteira (window function).
    ROUND(valor_carteira / SUM(valor_carteira) OVER () * 100, 1)
                                                   AS participacao_carteira_pct
FROM resumo_por_faixa
ORDER BY
    CASE faixa_score
        WHEN 'Abaixo de 500' THEN 1
        WHEN '500 a 649'     THEN 2
        WHEN '650 a 749'     THEN 3
        ELSE 4
    END;


-- ----------------------------------------------------------------------------
-- 2) Taxa de inadimplência por faixa de renda e produto
--    Cruzamento para identificar segmentos de maior risco. O RANK() dentro de
--    cada faixa de renda (PARTITION BY) ordena os produtos do mais arriscado
--    para o menos arriscado.
-- ----------------------------------------------------------------------------
WITH resumo_segmento AS (
    SELECT
        faixa_renda,
        produto,
        COUNT(*)                                        AS total_contratos,
        COUNT(*) FILTER (WHERE dias_atraso > 30)        AS contratos_inadimplentes,
        AVG(CASE WHEN dias_atraso > 30 THEN 1.0 ELSE 0 END)
                                                        AS taxa_inadimplencia,
        AVG(valor)                                      AS ticket_medio
    FROM contratos
    GROUP BY faixa_renda, produto
)
SELECT
    faixa_renda,
    produto,
    total_contratos,
    contratos_inadimplentes,
    ROUND(taxa_inadimplencia * 100, 1)                  AS taxa_inadimplencia_pct,
    ROUND(ticket_medio, 2)                              AS ticket_medio,
    RANK() OVER (
        PARTITION BY faixa_renda
        ORDER BY taxa_inadimplencia DESC
    )                                                   AS ranking_risco_na_faixa
FROM resumo_segmento
ORDER BY faixa_renda, ranking_risco_na_faixa;


-- ----------------------------------------------------------------------------
-- 3) Análise de safra (vintage)
--    Agrupa os contratos pelo mês de contratação e mede a inadimplência de
--    cada safra, permitindo comparar a qualidade do crédito concedido ao
--    longo do tempo. A média móvel de 3 safras suaviza oscilações pontuais.
-- ----------------------------------------------------------------------------
WITH safras AS (
    SELECT
        DATE_TRUNC('month', data_contratacao)::DATE     AS safra,
        COUNT(*)                                        AS total_contratos,
        COUNT(*) FILTER (WHERE dias_atraso > 30)        AS contratos_inadimplentes,
        AVG(CASE WHEN dias_atraso > 30 THEN 1.0 ELSE 0 END)
                                                        AS taxa_inadimplencia,
        SUM(valor)                                      AS valor_concedido,
        AVG(score)                                      AS score_medio
    FROM contratos
    GROUP BY DATE_TRUNC('month', data_contratacao)::DATE
)
SELECT
    safra,
    total_contratos,
    contratos_inadimplentes,
    ROUND(taxa_inadimplencia * 100, 1)                  AS taxa_inadimplencia_pct,
    -- Média móvel das últimas 3 safras (incluindo a atual).
    ROUND(
        AVG(taxa_inadimplencia) OVER (
            ORDER BY safra
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) * 100, 1
    )                                                   AS taxa_media_movel_3_safras_pct,
    ROUND(valor_concedido, 2)                           AS valor_concedido,
    ROUND(score_medio, 0)                               AS score_medio
FROM safras
ORDER BY safra;


-- ----------------------------------------------------------------------------
-- 4) Evolução mensal da carteira
--    Volume concedido por mês, acumulado no período (SUM OVER) e variação da
--    taxa de inadimplência em relação ao mês anterior (LAG).
-- ----------------------------------------------------------------------------
WITH mensal AS (
    SELECT
        DATE_TRUNC('month', data_contratacao)::DATE     AS mes,
        COUNT(*)                                        AS contratos_concedidos,
        SUM(valor)                                      AS valor_concedido,
        AVG(CASE WHEN dias_atraso > 30 THEN 1.0 ELSE 0 END)
                                                        AS taxa_inadimplencia
    FROM contratos
    GROUP BY DATE_TRUNC('month', data_contratacao)::DATE
)
SELECT
    mes,
    contratos_concedidos,
    ROUND(valor_concedido, 2)                           AS valor_concedido,
    -- Valor acumulado desde o início da série.
    ROUND(SUM(valor_concedido) OVER (ORDER BY mes), 2)  AS valor_acumulado,
    ROUND(taxa_inadimplencia * 100, 1)                  AS taxa_inadimplencia_pct,
    -- Variação em pontos percentuais vs. mês anterior (NULL no primeiro mês).
    ROUND(
        (taxa_inadimplencia - LAG(taxa_inadimplencia) OVER (ORDER BY mes)) * 100,
        1
    )                                                   AS variacao_pp_vs_mes_anterior
FROM mensal
ORDER BY mes;


-- ----------------------------------------------------------------------------
-- 5) Ranking de risco dos contratos inadimplentes
--    Lista os contratos com maior exposição (valor - recuperado), com a
--    posição no ranking geral e dentro de cada produto (ROW_NUMBER), além do
--    percentual do valor em risco já recuperado.
-- ----------------------------------------------------------------------------
WITH inadimplentes AS (
    SELECT
        contrato_id,
        data_contratacao,
        produto,
        faixa_renda,
        score,
        dias_atraso,
        status,
        valor,
        valor_recuperado,
        valor - valor_recuperado                        AS valor_em_aberto
    FROM contratos
    WHERE dias_atraso > 30
)
SELECT
    ROW_NUMBER() OVER (ORDER BY valor_em_aberto DESC)   AS ranking_geral,
    ROW_NUMBER() OVER (
        PARTITION BY produto
        ORDER BY valor_em_aberto DESC
    )                                                   AS ranking_no_produto,
    contrato_id,
    data_contratacao,
    produto,
    faixa_renda,
    score,
    dias_atraso,
    status,
    ROUND(valor, 2)                                     AS valor,
    ROUND(valor_recuperado, 2)                          AS valor_recuperado,
    ROUND(valor_em_aberto, 2)                           AS valor_em_aberto,
    ROUND(valor_recuperado / NULLIF(valor, 0) * 100, 1) AS recuperacao_pct
FROM inadimplentes
ORDER BY valor_em_aberto DESC;


-- ----------------------------------------------------------------------------
-- 6) Recuperação de crédito por produto
--    Quanto do valor em risco (contratos com > 30 dias de atraso) já foi
--    recuperado, por produto, com o total geral na mesma consulta via
--    window function.
-- ----------------------------------------------------------------------------
WITH risco_por_produto AS (
    SELECT
        produto,
        COUNT(*)                                        AS contratos_inadimplentes,
        SUM(valor)                                      AS valor_em_risco,
        SUM(valor_recuperado)                           AS valor_recuperado
    FROM contratos
    WHERE dias_atraso > 30
    GROUP BY produto
)
SELECT
    produto,
    contratos_inadimplentes,
    ROUND(valor_em_risco, 2)                            AS valor_em_risco,
    ROUND(valor_recuperado, 2)                          AS valor_recuperado,
    ROUND(valor_recuperado / NULLIF(valor_em_risco, 0) * 100, 1)
                                                        AS taxa_recuperacao_pct,
    -- Recuperação consolidada de todos os produtos (para comparação).
    ROUND(
        SUM(valor_recuperado) OVER ()
        / NULLIF(SUM(valor_em_risco) OVER (), 0) * 100, 1
    )                                                   AS taxa_recuperacao_geral_pct
FROM risco_por_produto
ORDER BY taxa_recuperacao_pct DESC;
