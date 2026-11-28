# Limpeza e tratamento dos dados

Aqui está o registro do que foi feito com os dados da ANS desde o download até chegar no Power BI, e dos problemas que apareceram no caminho.

## Fontes

Baixei três arquivos do portal de dados abertos:

| Base | Arquivo | Linhas | Período |
|---|---|---|---|
| Operadoras (CADOP) | `Relatorio_cadop.csv` | 1.101 | cadastro atual |
| IGR | `pda-023-igr.csv` | 130.155 | jan/2015 a abr/2019 e mai/2021 a out/2026 |
| TR | `pda-048-taxa_de_resolutividade.csv` | 63.366 | jan/2015 a out/2019 |

Os três vêm separados por `;`, em UTF-8, com vírgula como decimal. O Registro ANS aparece nos três com 6 dígitos, então foi ele que usei para cruzar as bases.

## Como o pipeline está organizado

Usei PostgreSQL com três schemas (bronze, silver e gold) e o Pentaho para carregar e tratar os dados. O job `00_pipeline_completo.kjb` roda tudo em sequência, do CSV até a gold, em poucos segundos.

![Job do pipeline completo](img/00_pipeline_completo.png)

- **bronze:** os CSVs exatamente como vieram, tudo como texto. Guardei assim para ter sempre a referência da fonte, caso algo dê errado no tratamento.
- **silver:** dados limpos e tipados.
- **gold:** as visões que o Power BI lê.

## Bronze

Três transformações simples, uma por arquivo (CSV file input → Table output), chamadas pelo job `01_carga_bronze`.

![Job da bronze](img/01_carga_bronze.png)

Deixei todas as colunas como texto. Cada tabela ganhou duas colunas de controle, `arquivo_origem` e `dt_carga`.

Carga: 
1.101 operadoras, 
130.155 linhas de IGR, 
63.366 de TR.

## Silver

A limpeza foi feita no Pentaho, uma transformação por tabela, chamadas pelo job `02_carga_silver`. Em todas, o primeiro passo é o mesmo: tirar espaços sobrando e completar o Registro ANS com zeros à esquerda até 6 dígitos, já que é a chave de ligação entre as bases.

![Job da silver](img/02_carga_silver.png)

### Operadoras (04_silver_operadora)

![Transformação 04](img/04_silver_operadora.png)

1. **Table input:** lê o cadastro da bronze.
2. **String operations:** tira espaços, completa o Registro ANS e deixa a UF em maiúsculas.
3. **Replace in string:** remove o ".0" do fim do número do endereço (`1001.0` → `1001`).
4. **Select values:** converte a data de registro de texto para data.
5. **Table output:** grava na `silver.operadora`.

CEP, CNPJ e número do endereço continuaram como texto: são códigos, e virar número faria perder zeros à esquerda e valores como "S/N".

### IGR (05_silver_igr)

![Transformação 05](img/05_silver_igr.png)

1. **Table input:** lê o IGR da bronze.
2. **String operations:** tira espaços e completa o Registro ANS.
3. **Select values:** converte o IGR (que vem com vírgula), as quantidades e as competências (`2019-10` vira 01/10/2019).
4. **Sort rows:** ordena por operadora, competência e cobertura, com a atualização mais recente e o maior número de beneficiários primeiro.
5. **Unique rows:** fica com a primeira linha de cada operadora + competência + cobertura. Aqui saem as 19 duplicatas.
6. **Table output:** grava 130.136 linhas na `silver.igr`.

### TR (06_silver_tr)

![Transformação 06](img/06_silver_tr.png)

Mesma estrutura do IGR, com a chave operadora + competência + natureza. O Unique rows não removeu nenhuma linha: a TR não tinha duplicatas.

### Operadoras que saíram do mercado (07_silver_operadoras_historicas)

![Transformação 07](img/07_silver_operadoras_historicas.png)

1. **Table input (igr e tr):** lê as operadoras que aparecem nas duas bases já tratadas.
2. **Append streams:** junta as duas listas.
3. **Sort rows + Unique rows:** fica com uma linha por operadora, com a razão social mais recente.
4. **Table input (operadoras) + Stream lookup:** procura cada uma no cadastro atual.
5. **Filter rows:** deixa passar só as que não foram encontradas.
6. **Add constants:** marca como inativa (`fl_ativa_cadop = falso`).
7. **Select values:** mantém só as colunas da tabela.
8. **Table output:** acrescenta na `silver.operadora`, sem apagar o que já estava lá.

Essa transformação precisa rodar depois da 04. Na primeira vez que rodei, a tabela de operadoras estava vazia, nenhuma operadora foi "encontrada" e todas entraram como inativas. No job da silver, a ordem já garante isso.

Resultado: 1.632 operadoras aparecem no IGR ou na TR, e 682 delas não estão mais no cadastro. A `silver.operadora` ficou com 1.783 operadoras: 1.101 ativas e 682 que saíram do mercado.

## Gold

Deixei a gold enxuta, só com o que precisava estar no banco. O script `sql/03_gold_analises.sql` é executado pelo job `03_carga_gold`.

![Job da gold](img/03_carga_gold.png)

O que tem na gold:

- `dim_operadora`: as operadoras, com "Não informada" na modalidade das que não estão mais no cadastro;
- `fato_igr`: o IGR mês a mês;
- `fato_tr`: a TR mês a mês, só a natureza Geral, com o porte da operadora;
- `correlacao`: o Spearman entre porte, IGR e TR, que é chato de fazer em DAX.

IGR, TR, ranking e outliers ficaram como medidas no Power BI, para responderem aos filtros de cobertura e período.

## Problemas encontrados

**Duplicatas no IGR.** 19 linhas repetidas para a mesma operadora, mês e cobertura, normalmente com o nome diferente (com e sem "EM LIQUIDAÇÃO EXTRAJUDICIAL"). A ideia era ficar com a linha atualizada mais recentemente, mas, conferindo depois, todas as duplicatas estavam no período sem data de atualização. Na prática, o desempate foi pelo maior número de beneficiários, que era o segundo critério da ordenação.

**Datas de atualização vazias.** Todo o IGR de 2015 a 2019 vem sem data de atualização: 63.266 linhas na bronze e 63.247 na silver. A diferença de 19 são justamente as duplicatas, o que confirmou o ponto acima.

**Operadoras que não estão no cadastro.** O CADOP é uma foto de hoje, e o IGR e a TR são histórico. Das 1.632 operadoras que aparecem nas duas bases, 682 não existem mais no cadastro. Decidi mantê-las, marcadas como "saíram do mercado". Se eu descartasse, o mercado de 2015 a 2019 ia parecer melhor do que era, porque boa parte das piores operadoras está nesse grupo (muitas são massas falidas ou estão em liquidação).

**Operadoras ativas sem dados.** No sentido contrário, 151 operadoras do cadastro não aparecem nem no IGR nem na TR. Ficaram na dimensão sem impacto nas análises.

**IGR distorcido em operadoras pequenas.** O IGR é reclamações por 100 mil beneficiários, então base pequena gera número absurdo. Teve caso de 15 reclamações para 1 beneficiário, IGR de 1,5 milhão. Para não distorcer o ranking, defini uma base mínima: média de pelo menos 1.000 beneficiários no período e pelo menos 10 demandas na TR. Quem não atinge continua nos totais e aparece nos outliers, só não entra no ranking, nas notas e na correlação. 
Para decidir a partir de que tamanho o índice fica confiável, olhei quanto uma única reclamação muda o IGR da operadora no período de análise (jan/2015 a abr/2019, 52 meses). O IGR do período é:

IGR = reclamações × 100.000 ÷ soma dos beneficiários de todos os meses

A soma dos beneficiários é a média mensal × 52. Então cada reclamação a mais soma ao IGR:

100.000 ÷ (média de beneficiários × 52)

| Média de beneficiários | Uma reclamação a mais soma ao IGR |
|---|---|
| 10 | 192,3 |
| 100 | 19,2 |
| 1.000 | 1,9 |
| 10.000 | 0,2 |

O IGR do mercado no período é 14,68. Com 100 beneficiários, uma única reclamação já leva a operadora acima da média do mercado inteiro. Com 1.000, ela move o índice em menos de 2 pontos. Por isso usei 1.000 beneficiários de média como corte: abaixo disso, a posição da operadora depende de uma ou duas reclamações.

Na TR, a lógica é a mesma. TR = demandas resolvidas ÷ total de demandas × 100, então cada demanda vale 100 ÷ total de demandas pontos percentuais:

| Total de demandas | Uma demanda muda a TR em |
|---|---|
| 2 | 50 p.p. |
| 10 | 10 p.p. |
| 30 | 3,3 p.p. |

Usei pelo menos 10 demandas. Escolhido para não tirar operadoras demais do ranking.

**Períodos que não se encaixam.** A TR vai até out/2019. O IGR para em abr/2019 e só volta em mai/2021. Então o único período com as duas bases juntas é jan/2015 a abr/2019, e é nele que estão o ranking, a correlação e os outliers. O IGR de 2023 em diante entrou numa análise separada.

**Natureza "Geral" na TR.** A TR vem em três naturezas, e a Geral já é a soma de Assistencial e Não Assistencial. Usei só a Geral, senão as demandas seriam contadas em dobro.

**Porte.** No IGR, o porte é informado por cobertura, então a mesma operadora pode ser grande na médica e pequena na odontológica. A TR não tem porte nenhum. Para conseguir comparar a TR por porte, peguei o porte que a ANS informou no IGR para a cobertura com mais beneficiários da operadora em cada mês. Os meses com TR e sem IGR (mai a out/2019) ficam sem porte, mas estão fora do período de análise.

