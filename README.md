# Saúde suplementar: reclamações x resolutividade (ANS)

Desafio técnico para a vaga de Analista de BI Pleno na Nexdom.

A ideia foi cruzar três bases abertas da ANS (cadastro de operadoras, IGR e Taxa de Resolutividade) para responder quem reclama mais proporcionalmente ao tamanho, quem reclama muito e resolve pouco, e se o porte da operadora tem alguma relação com isso.

O que tem aqui:

- [Relatório técnico](docs/relatorio_tecnico.docx)
- [Insights executivos](docs/insights_executivos.docx)
- [Painel no Power BI](dashboard/painel_ans_nexdom.pbix) (e [prints](dashboard/prints), para quem não tiver o Power BI)
- [Pipeline de dados](pentaho): jobs e transformações do Pentaho
- [Scripts SQL](sql) das camadas do banco
- [Limpeza e tratamento dos dados](docs/limpeza_e_tratamento.md), com os problemas que encontrei nas bases e o que fiz com cada um

## Como montei

Usei PostgreSQL com três camadas e o Pentaho para a carga e o tratamento:

```
CSVs da ANS → bronze → silver → gold → Power BI
             Pentaho   Pentaho   SQL
```

- **bronze:** os CSVs como vieram, tudo em texto
- **silver:** dados limpos, com tipo certo, Registro ANS padronizado e sem duplicata
- **gold:** as visões que o Power BI lê

No Power BI montei um modelo estrela (fatos de IGR e TR, dimensões de operadora, calendário, cobertura e porte). Os indicadores, o ranking e os outliers são medidas DAX, para mudarem junto com os filtros de cobertura e período. A única conta que ficou no SQL foi a correlação de Spearman, porque em DAX ela fica complicada demais.

O Figma eu usei só para desenhar o fundo das páginas do painel.

## Pastas

```
dashboard/    o .pbix e os prints das páginas
data/         os CSVs (não estão no Git, ver abaixo)
docs/         relatório, insights, documento de limpeza e prints do Pentaho
pentaho/      jobs (.kjb) e transformações (.ktr)
sql/          scripts das tabelas e da gold
```

No Pentaho, o `00_pipeline_completo.kjb` chama os outros três jobs em ordem: `01_carga_bronze`, `02_carga_silver` e `03_carga_gold`.

## Para rodar na sua máquina

**Precisa ter:** PostgreSQL, Pentaho Data Integration 9.4 (Community) com Java 11, o driver JDBC do PostgreSQL na pasta `data-integration/lib` e o Power BI Desktop. Com Java mais novo que o 11, o Pentaho 9.4 costuma dar problema.

**1. Dados.** Baixe os três arquivos e coloque na pasta `data/` com estes nomes:

- `Relatorio_cadop.csv`: [operadoras ativas](https://dados.gov.br/dados/organizacoes/visualizar/agencia-nacional-de-saude-suplementar)
- `pda-023-igr.csv`: [IGR](https://dados.gov.br/dados/conjuntos-dados/indice-geral-de-reclamacoes)
- `pda-048-taxa_de_resolutividade.csv`: [Taxa de Resolutividade](https://dados.gov.br/dados/conjuntos-dados/taxa-de-resolutividade-tr)

A pasta `data/` está no `.gitignore` porque os arquivos são públicos e pesados.

**2. Banco.** Crie um banco chamado `ans_nexdom` e rode no pgAdmin o `sql/01_bronze_ddl.sql` e depois o `sql/02_silver_ddl.sql`. O script da gold o Pentaho roda sozinho.

**3. Pentaho.** Dois ajustes antes de rodar:

- A senha do banco não está nos arquivos. As transformações leem a variável `${DB_PASS}`. Crie ela em **Edit → Edit the kettle.properties file** com a senha do usuário `postgres` e reinicie o Spoon. A conexão aponta para `localhost:5432`, banco `ans_nexdom`, usuário `postgres`.


**4. Pipeline.** Abra o `pentaho/00_pipeline_completo.kjb` e clique em Run. 

**5. Painel.** O `.pbix` já vem com os dados importados, então dá para abrir e navegar direto. Para atualizar a partir do seu banco, ajuste o servidor e a senha em **Transformar dados → Configurações da fonte de dados** e clique em Atualizar. 

## O painel

Três páginas:

- **Resumo:** as perguntas do desafio respondidas direto, mais algumas que achei relevantes.
- **Panorama do mercado:** indicadores gerais, melhores e piores, reclamações x resolução, evolução no tempo, modalidade e porte, correlações.
- **Detalhe das operadoras:** quem são os outliers e o ranking completo, com busca por operadora.

| Resumo | Panorama do mercado | Detalhe das operadoras |
|---|---|---|
| ![Resumo](dashboard/prints/resumo.png) | ![Panorama](dashboard/prints/panorama.png) | ![Detalhe](dashboard/prints/detalhe.png) |

## Decisões que tomei

- **Período:** as análises que juntam IGR e TR usam jan/2015 a abr/2019, que é o único intervalo em que as duas bases existem. A TR acaba em 2019 e o IGR tem um buraco entre mai/2019 e abr/2021. O IGR de 2023 em diante entrou numa análise separada.
- **IGR e TR do período:** somei reclamações e beneficiários (ou demandas resolvidas e totais) de todos os meses antes de dividir, em vez de tirar a média dos valores mensais. Assim um mês com poucos beneficiários não pesa igual a um mês cheio.
- **Base mínima:** operadora muito pequena gera IGR absurdo (teve caso de 15 reclamações para 1 beneficiário). Para o ranking, as notas e a correlação, só entram operadoras com média de 1.000 beneficiários ou mais e pelo menos 10 demandas na TR. Os cortes são meus, não da ANS; a lógica está explicada no documento de limpeza e o critério fica na medida `Elegível`.
- **Score:** metade pela posição no IGR (quanto menor, melhor) e metade pela posição na TR, comparando só operadoras elegíveis da mesma cobertura.
- **Correlação:** usei Spearman porque os dados têm muitos extremos e ele trabalha com a posição, não com o valor.
- **Outliers:** método IQR, com os limites calculados entre as elegíveis.
- **Operadoras que saíram do mercado:** mantive na análise. Muitas estão entre as piores e tirar elas deixaria o mercado com cara melhor do que era.

## Limitações

- Não dá para juntar IGR e TR nos anos recentes, porque a TR para em out/2019.
- O arquivo do IGR "metodologia 2023+" traz dados desde 2015 e não consegui confirmar se os anos antigos foram recalculados. Por isso não comparo os dois períodos diretamente.
- A TR não vem por cobertura nem com porte. Usei o porte que a ANS informa no IGR, na cobertura com mais beneficiários da operadora.
- Os resultados mostram associação, não causa.
