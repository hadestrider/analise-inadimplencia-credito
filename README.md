# Análise de Inadimplência de Crédito

Projeto de análise de dados que investiga **onde está o risco de inadimplência em uma carteira de crédito**: quais faixas de score e de renda concentram os atrasos, quais produtos apresentam maior taxa de inadimplência, como as safras de contratação evoluem e quanto do valor em risco já foi recuperado.

> **Aviso — dados sintéticos:** todos os dados deste projeto são **100% sintéticos**, gerados exclusivamente para demonstração. Nenhum dado real de cliente, empresa ou instituição financeira foi utilizado, e os resultados não descrevem nenhuma carteira real.

## Problema

Em uma carteira de crédito, olhar apenas para a taxa geral de inadimplência esconde onde o problema realmente está. Gestores de risco precisam responder perguntas como:

- O score de crédito realmente separa bons e maus pagadores nesta carteira?
- Quais produtos e faixas de renda concentram os atrasos?
- As safras (meses de contratação) mais recentes estão melhores ou piores?
- Qual é a exposição financeira real — e quanto dela já foi recuperado?

## Solução

Duas frentes complementares sobre a mesma base de 120 contratos sintéticos:

1. **SQL analítico** (`sql/consultas_analiticas.sql`) — consultas com CTEs e window functions: inadimplência por faixa de score e de renda, cruzamento renda × produto com ranking de risco, análise de safra (vintage) com média móvel, evolução mensal com acumulado e variação mês a mês (LAG), ranking dos contratos de maior exposição e recuperação por produto.
2. **Python sem dependências** (`python/analise_inadimplencia.py`) — script usando somente a biblioteca padrão (`csv`, `statistics`, `collections`, `pathlib`) que lê o CSV, imprime as métricas principais e gera o relatório `relatorio.md`.

**Definição adotada:** contrato inadimplente é aquele com **mais de 30 dias de atraso** (`dias_atraso > 30`), incluindo os renegociados.

## Stack

- **SQL** (sintaxe PostgreSQL: CTEs, `FILTER`, `RANK`, `ROW_NUMBER`, `LAG`, médias móveis)
- **Python 3** (somente biblioteca padrão — roda em qualquer ambiente, sem `pip install`)
- **CSV** como formato da base sintética

## Estrutura do projeto

```
analise-inadimplencia-credito/
├── README.md
├── relatorio.md                     # gerado pelo script Python
├── dados/
│   └── contratos_sinteticos.csv     # 120 contratos sintéticos
├── sql/
│   └── consultas_analiticas.sql     # consultas analíticas comentadas
└── python/
    └── analise_inadimplencia.py     # análise em Python (stdlib)
```

### Dicionário de dados (`contratos_sinteticos.csv`)

| Coluna | Descrição |
| --- | --- |
| `contrato_id` | Identificador do contrato (ex.: `CTR-0001`) |
| `data_contratacao` | Data de contratação (2024–2025) |
| `produto` | Cartão de Crédito, Empréstimo Pessoal, Financiamento de Veículo ou Crédito Consignado |
| `valor` | Valor contratado (R$) |
| `faixa_renda` | Faixa de renda mensal do contratante |
| `score` | Score de crédito (300 a 950) |
| `dias_atraso` | Dias de atraso na data de referência |
| `status` | Adimplente, Inadimplente ou Renegociado |
| `valor_recuperado` | Valor já recuperado do contrato (R$) |

A base foi gerada com premissas estatísticas plausíveis: o score tende a crescer com a faixa de renda, a probabilidade de atraso cai conforme o score sobe e produtos com garantia ou desconto em folha atrasam menos que o cartão de crédito.

## Como rodar

### Python

```bash
python3 python/analise_inadimplencia.py
```

O script imprime as métricas no terminal e gera/atualiza o `relatorio.md` na raiz do projeto. Não há dependências para instalar.

### SQL

Crie a tabela `contratos` no seu banco (PostgreSQL) e importe o CSV:

```sql
CREATE TABLE contratos (
    contrato_id      VARCHAR,
    data_contratacao DATE,
    produto          VARCHAR,
    valor            NUMERIC,
    faixa_renda      VARCHAR,
    score            INTEGER,
    dias_atraso      INTEGER,
    status           VARCHAR,
    valor_recuperado NUMERIC
);
-- psql: \copy contratos FROM 'dados/contratos_sinteticos.csv' CSV HEADER
```

Depois execute as consultas de `sql/consultas_analiticas.sql` na ordem em que aparecem — cada uma é independente e comentada.

## Resultados e insights

Resultados calculados pelo script Python sobre os 120 contratos sintéticos (valores conferem com a saída do script e com o `relatorio.md` gerado):

- **Visão geral:** 29 dos 120 contratos estão inadimplentes (**24,2%**). A carteira soma **R$ 4.885.856,19**, com ticket médio de **R$ 40.715,47**. O valor em risco é de **R$ 1.055.255,44**, dos quais **R$ 318.627,43 (30,2%)** já foram recuperados.
- **O score separa bem o risco:** a inadimplência cai de forma consistente conforme o score sobe — **40,9%** abaixo de 500 (9/22), **32,7%** entre 500 e 649 (16/49), **14,3%** entre 650 e 749 (3/21) e apenas **3,6%** com 750 ou mais (1/28). Ou seja, 25 dos 29 inadimplentes (86,2%) têm score abaixo de 650, o que sugere revisar limites e critérios de concessão nessa faixa.
- **Renda acompanha o risco:** contratos de quem ganha até R$ 3 mil têm **34,1%** de inadimplência (15/44), contra **14,3%** na faixa de R$ 6 mil a R$ 10 mil (3/21) e **0%** acima de R$ 10 mil (0/15 — amostra pequena, interpretar com cautela).
- **Frequência ≠ exposição:** o **Cartão de Crédito** tem a maior taxa de inadimplência (**40,7%**, 11/27), mas ticket médio baixo (R$ 8.327,76). Já o **Financiamento de Veículo** inadimple menos (**25,7%**, 9/35), porém concentra **R$ 663.933,99 — 62,9% de todo o valor em risco** — por causa do ticket médio de R$ 78.178,97. Priorizar cobrança só pela taxa desviaria o foco de onde está o dinheiro.
- **Recuperação ainda baixa:** apenas **30,2%** do valor em risco foi recuperado, indicando espaço para fortalecer renegociação e cobrança, principalmente nos contratos de maior valor em aberto (o ranking da consulta 5 do SQL lista essas prioridades).

## Próximos passos

- Análise de safra por meses de maturação (curvas de vintage comparáveis entre safras).
- Segmentação por faixa de atraso (31–60, 61–90, 91+ dias) para priorizar ações de cobrança.
- Modelo preditivo simples de probabilidade de inadimplência (regressão logística) usando score, renda e produto.
- Painel em Power BI conectado às consultas SQL para acompanhamento mensal da carteira.

---

Projeto de portfólio de [Bruno Rodrigues Morais](https://www.linkedin.com/in/bruno-rodrigues-morais/) — Senior Data Analyst. Dados sintéticos, sem informações reais de clientes.
