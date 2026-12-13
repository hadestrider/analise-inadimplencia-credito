"""Análise de inadimplência de crédito sobre dados 100% sintéticos.

Lê ``dados/contratos_sinteticos.csv``, imprime as principais métricas de
risco no terminal e gera ``relatorio.md`` na raiz do projeto.

Usa somente a biblioteca padrão do Python (csv, statistics, collections,
pathlib), sem nenhuma dependência externa:

    python3 python/analise_inadimplencia.py

Definição adotada: um contrato é considerado inadimplente quando está com
mais de 30 dias de atraso (``dias_atraso > 30``), independentemente do
status registrado (Inadimplente ou Renegociado).
"""

import csv
import statistics
from collections import defaultdict
from pathlib import Path

# Caminhos resolvidos a partir da localização deste script, para o projeto
# funcionar de qualquer diretório de trabalho.
RAIZ_PROJETO = Path(__file__).resolve().parent.parent
CAMINHO_CSV = RAIZ_PROJETO / "dados" / "contratos_sinteticos.csv"
CAMINHO_RELATORIO = RAIZ_PROJETO / "relatorio.md"

LIMITE_DIAS_INADIMPLENCIA = 30

FAIXAS_SCORE = [
    ("Abaixo de 500", lambda score: score < 500),
    ("500 a 649", lambda score: 500 <= score < 650),
    ("650 a 749", lambda score: 650 <= score < 750),
    ("750 ou mais", lambda score: score >= 750),
]

# Ordem lógica (crescente) das faixas de renda presentes no CSV.
ORDEM_FAIXAS_RENDA = [
    "Até R$ 3 mil",
    "R$ 3 mil a R$ 6 mil",
    "R$ 6 mil a R$ 10 mil",
    "Acima de R$ 10 mil",
]


def formatar_moeda(valor: float) -> str:
    """Formata um valor em reais no padrão pt-BR (ex.: R$ 1.234,56)."""
    texto = f"{valor:,.2f}"  # separador de milhar "," e decimal "."
    texto = texto.replace(",", "X").replace(".", ",").replace("X", ".")
    return f"R$ {texto}"


def formatar_percentual(fracao: float) -> str:
    """Formata uma fração (0 a 1) como percentual pt-BR com 1 casa decimal."""
    return f"{fracao * 100:.1f}".replace(".", ",") + "%"


def carregar_contratos(caminho: Path) -> list[dict]:
    """Lê o CSV e converte os campos numéricos para int/float."""
    with caminho.open(newline="", encoding="utf-8") as arquivo:
        contratos = []
        for linha in csv.DictReader(arquivo):
            contratos.append(
                {
                    "contrato_id": linha["contrato_id"],
                    "data_contratacao": linha["data_contratacao"],
                    "produto": linha["produto"],
                    "valor": float(linha["valor"]),
                    "faixa_renda": linha["faixa_renda"],
                    "score": int(linha["score"]),
                    "dias_atraso": int(linha["dias_atraso"]),
                    "status": linha["status"],
                    "valor_recuperado": float(linha["valor_recuperado"]),
                }
            )
    return contratos


def eh_inadimplente(contrato: dict) -> bool:
    return contrato["dias_atraso"] > LIMITE_DIAS_INADIMPLENCIA


def resumir_grupo(contratos: list[dict]) -> dict:
    """Métricas básicas de um grupo de contratos."""
    total = len(contratos)
    inadimplentes = [c for c in contratos if eh_inadimplente(c)]
    return {
        "total": total,
        "inadimplentes": len(inadimplentes),
        "taxa_inadimplencia": len(inadimplentes) / total if total else 0.0,
        "valor_total": sum(c["valor"] for c in contratos),
        "ticket_medio": statistics.mean(c["valor"] for c in contratos) if total else 0.0,
    }


def agrupar(contratos: list[dict], chave) -> dict[str, list[dict]]:
    grupos: dict[str, list[dict]] = defaultdict(list)
    for contrato in contratos:
        grupos[chave(contrato)].append(contrato)
    return dict(grupos)


def faixa_do_score(score: int) -> str:
    for rotulo, pertence in FAIXAS_SCORE:
        if pertence(score):
            return rotulo
    raise ValueError(f"Score fora das faixas definidas: {score}")


def montar_tabela(cabecalho: list[str], linhas: list[list[str]]) -> str:
    """Monta uma tabela Markdown simples."""
    separador = ["---"] * len(cabecalho)
    todas = [cabecalho, separador, *linhas]
    return "\n".join("| " + " | ".join(linha) + " |" for linha in todas)


def analisar(contratos: list[dict]) -> dict:
    """Calcula todas as métricas exibidas no terminal e no relatório."""
    geral = resumir_grupo(contratos)
    inadimplentes = [c for c in contratos if eh_inadimplente(c)]

    valor_em_risco = sum(c["valor"] for c in inadimplentes)
    valor_recuperado = sum(c["valor_recuperado"] for c in inadimplentes)

    por_score = {
        rotulo: resumir_grupo(grupo)
        for rotulo, grupo in agrupar(contratos, lambda c: faixa_do_score(c["score"])).items()
    }
    # Mantém a ordem crescente das faixas, mesmo se alguma estiver vazia.
    por_score = {rotulo: por_score[rotulo] for rotulo, _ in FAIXAS_SCORE if rotulo in por_score}

    por_produto = {
        produto: resumir_grupo(grupo)
        for produto, grupo in agrupar(contratos, lambda c: c["produto"]).items()
    }
    # Ordena os produtos do maior para o menor risco.
    por_produto = dict(
        sorted(por_produto.items(), key=lambda item: item[1]["taxa_inadimplencia"], reverse=True)
    )

    por_renda_bruto = {
        faixa: resumir_grupo(grupo)
        for faixa, grupo in agrupar(contratos, lambda c: c["faixa_renda"]).items()
    }
    # Ordena da menor para a maior renda; faixas inesperadas vão para o fim.
    por_renda = {
        faixa: por_renda_bruto[faixa]
        for faixa in [*ORDEM_FAIXAS_RENDA, *sorted(por_renda_bruto)]
        if faixa in por_renda_bruto
    }

    return {
        "geral": geral,
        "valor_em_risco": valor_em_risco,
        "valor_recuperado": valor_recuperado,
        "taxa_recuperacao": valor_recuperado / valor_em_risco if valor_em_risco else 0.0,
        "por_score": por_score,
        "por_produto": por_produto,
        "por_renda": por_renda,
    }


def linhas_da_tabela(resumos: dict[str, dict]) -> list[list[str]]:
    return [
        [
            nome,
            str(resumo["total"]),
            str(resumo["inadimplentes"]),
            formatar_percentual(resumo["taxa_inadimplencia"]),
            formatar_moeda(resumo["ticket_medio"]),
        ]
        for nome, resumo in resumos.items()
    ]


def imprimir_resumo(resultado: dict) -> None:
    geral = resultado["geral"]
    print("=" * 64)
    print("ANÁLISE DE INADIMPLÊNCIA DE CRÉDITO (dados sintéticos)")
    print("=" * 64)
    print(f"Contratos analisados........: {geral['total']}")
    print(
        f"Inadimplentes (>30 dias)....: {geral['inadimplentes']} "
        f"({formatar_percentual(geral['taxa_inadimplencia'])})"
    )
    print(f"Valor total da carteira.....: {formatar_moeda(geral['valor_total'])}")
    print(f"Ticket médio................: {formatar_moeda(geral['ticket_medio'])}")
    print(f"Valor em risco..............: {formatar_moeda(resultado['valor_em_risco'])}")
    print(
        f"Valor recuperado............: {formatar_moeda(resultado['valor_recuperado'])} "
        f"({formatar_percentual(resultado['taxa_recuperacao'])} do valor em risco)"
    )

    for titulo, resumos in [
        ("Inadimplência por faixa de score", resultado["por_score"]),
        ("Inadimplência por produto (maior risco primeiro)", resultado["por_produto"]),
        ("Inadimplência por faixa de renda", resultado["por_renda"]),
    ]:
        print(f"\n{titulo}:")
        for nome, resumo in resumos.items():
            print(
                f"  {nome:<28} {resumo['inadimplentes']:>3}/{resumo['total']:<3} "
                f"({formatar_percentual(resumo['taxa_inadimplencia']):>6})  "
                f"ticket médio {formatar_moeda(resumo['ticket_medio'])}"
            )


def gerar_relatorio(resultado: dict, caminho: Path) -> None:
    geral = resultado["geral"]
    cabecalho = ["Grupo", "Contratos", "Inadimplentes", "Taxa de inadimplência", "Ticket médio"]

    conteudo = f"""# Relatório de Inadimplência de Crédito

> **Aviso:** relatório gerado automaticamente a partir de dados **100%
> sintéticos** (`dados/contratos_sinteticos.csv`). Nenhum dado real de
> cliente ou instituição foi utilizado.

Contrato inadimplente = mais de {LIMITE_DIAS_INADIMPLENCIA} dias de atraso.

## Visão geral

- Contratos analisados: **{geral['total']}**
- Inadimplentes: **{geral['inadimplentes']}** ({formatar_percentual(geral['taxa_inadimplencia'])})
- Valor total da carteira: **{formatar_moeda(geral['valor_total'])}**
- Ticket médio: **{formatar_moeda(geral['ticket_medio'])}**
- Valor em risco (contratos inadimplentes): **{formatar_moeda(resultado['valor_em_risco'])}**
- Valor recuperado: **{formatar_moeda(resultado['valor_recuperado'])}** ({formatar_percentual(resultado['taxa_recuperacao'])} do valor em risco)

## Inadimplência por faixa de score

{montar_tabela(cabecalho, linhas_da_tabela(resultado['por_score']))}

## Inadimplência por produto

{montar_tabela(cabecalho, linhas_da_tabela(resultado['por_produto']))}

## Inadimplência por faixa de renda

{montar_tabela(cabecalho, linhas_da_tabela(resultado['por_renda']))}
"""
    caminho.write_text(conteudo, encoding="utf-8")


def main() -> None:
    contratos = carregar_contratos(CAMINHO_CSV)
    resultado = analisar(contratos)
    imprimir_resumo(resultado)
    gerar_relatorio(resultado, CAMINHO_RELATORIO)
    print(f"\nRelatório gerado em: {CAMINHO_RELATORIO}")


if __name__ == "__main__":
    main()
