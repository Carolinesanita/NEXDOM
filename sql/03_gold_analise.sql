
-- Período de análise: jan/2015 a abr/2019 (único período com IGR e TR juntos)
-- Para o ranking, só entram operadoras com média de pelo menos 1.000
-- beneficiários e pelo menos 10 demandas na TR


-- 1. Indicadores de cada operadora no período, por cobertura
-- IGR e TR recalculados com os totais do período:
--   IGR = reclamações / beneficiários * 100.000
--   TR  = demandas resolvidas / total de demandas * 100
-- Porte pela regra da ANS: até 20 mil pequeno, até 100 mil médio, acima grande

drop table if exists gold.indicadores;
create table gold.indicadores as
with reclamacoes_periodo as (
    select registro_ans,
           cobertura,
           sum(qtd_reclamacoes) as reclamacoes,
           sum(qtd_beneficiarios) as beneficiarios,
           round(avg(qtd_beneficiarios)) as media_beneficiarios
    from silver.igr
    where competencia between '2015-01-01' and '2019-04-01'
    group by registro_ans, cobertura
),
resolutividade_periodo as (
    select registro_ans,
           sum(numerador) as resolvidas,
           sum(denominador) as demandas
    from silver.tr
    where natureza = 'Geral'
      and competencia between '2015-01-01' and '2019-04-01'
    group by registro_ans
)
select r.registro_ans,
       o.razao_social,
       coalesce(o.modalidade, 'Não informada') as modalidade,
       r.cobertura,
       r.media_beneficiarios,
       case when r.media_beneficiarios is null then null
            when r.media_beneficiarios < 20000 then 'Pequeno'
            when r.media_beneficiarios <= 100000 then 'Médio'
            else 'Grande' end as porte,
       r.reclamacoes,
       r.beneficiarios,
       round(r.reclamacoes * 100000.0 / nullif(r.beneficiarios, 0), 2) as igr,
       t.resolvidas,
       t.demandas,
       round(t.resolvidas * 100.0 / nullif(t.demandas, 0), 2) as tr,
       coalesce(r.media_beneficiarios >= 1000 and t.demandas >= 10, false) as elegivel
from reclamacoes_periodo r
join silver.operadora o on o.registro_ans = r.registro_ans
left join resolutividade_periodo t on t.registro_ans = r.registro_ans;


-- 2. Ranking por cobertura
-- Cada operadora recebe uma nota de 0 a 1 em cada indicador, conforme a
-- posição dela entre as demais (quanto menor o IGR e maior a TR, melhor).
-- Score = 50% nota do IGR + 50% nota da TR. Posição 1 = melhor operadora.

drop table if exists gold.ranking;
create table gold.ranking as
with notas as (
    select *,
           1 - percent_rank() over (partition by cobertura order by igr) as nota_igr,
           percent_rank() over (partition by cobertura order by tr) as nota_tr
    from gold.indicadores
    where elegivel
)
select *,
       round((50 * nota_igr + 50 * nota_tr)::numeric, 2) as score,
       rank() over (partition by cobertura order by nota_igr + nota_tr desc) as posicao
from notas;


-- 3. Correlação de Spearman entre porte, IGR e TR, por cobertura
-- Spearman é a correlação calculada sobre as posições, e não sobre os
-- valores, por isso não é distorcida pelos extremos.
-- Em caso de empate, a operadora fica com a posição média do grupo.
-- Resultado de -1 a 1: perto de 0 = sem relação.

drop table if exists gold.correlacao;
create table gold.correlacao as
with posicoes as (
    select cobertura,
           rank() over (partition by cobertura order by media_beneficiarios)
             + (count(*) over (partition by cobertura, media_beneficiarios) - 1) / 2.0 as pos_porte,
           rank() over (partition by cobertura order by igr)
             + (count(*) over (partition by cobertura, igr) - 1) / 2.0 as pos_igr,
           rank() over (partition by cobertura order by tr)
             + (count(*) over (partition by cobertura, tr) - 1) / 2.0 as pos_tr
    from gold.indicadores
    where elegivel
)
select cobertura,
       count(*) as operadoras,
       round(corr(pos_porte, pos_igr)::numeric, 3) as porte_x_igr,
       round(corr(pos_porte, pos_tr)::numeric, 3) as porte_x_tr,
       round(corr(pos_igr, pos_tr)::numeric, 3) as igr_x_tr
from posicoes
group by cobertura;


-- 4. Outliers pelo método IQR, por cobertura
-- Os limites são calculados só com as operadoras elegíveis, para não
-- serem puxados pelas muito pequenas. Depois, todas são comparadas
-- com esses limites. A coluna elegivel mostra quem tem base pequena.

drop table if exists gold.outliers;
create table gold.outliers as
with quartis as (
    select cobertura,
           percentile_cont(0.25) within group (order by igr) as igr_q1,
           percentile_cont(0.75) within group (order by igr) as igr_q3,
           percentile_cont(0.25) within group (order by tr) as tr_q1,
           percentile_cont(0.75) within group (order by tr) as tr_q3
    from gold.indicadores
    where elegivel
    group by cobertura
)
select i.registro_ans,
       i.razao_social,
       i.cobertura,
       i.porte,
       i.media_beneficiarios,
       i.igr,
       i.tr,
       i.elegivel,
       case when i.igr > q.igr_q3 + 1.5 * (q.igr_q3 - q.igr_q1) then 'IGR muito alto'
            when i.igr < q.igr_q1 - 1.5 * (q.igr_q3 - q.igr_q1) then 'IGR muito baixo'
            else 'Normal' end as situacao_igr,
       case when i.tr is null then 'Sem TR'
            when i.tr < q.tr_q1 - 1.5 * (q.tr_q3 - q.tr_q1) then 'TR muito baixa'
            when i.tr > q.tr_q3 + 1.5 * (q.tr_q3 - q.tr_q1) then 'TR muito alta'
            else 'Normal' end as situacao_tr
from gold.indicadores i
join quartis q on q.cobertura = i.cobertura
where i.igr is not null;


-- 5. Evolução mensal do mercado, por cobertura
-- Usa a série completa do IGR (não só o período do ranking).
-- A TR só existe até out/2019 e o IGR não tem dados entre mai/2019 e abr/2021.

drop table if exists gold.evolucao;
create table gold.evolucao as
with igr_mes as (
    select competencia,
           cobertura,
           round(sum(qtd_reclamacoes) * 100000.0 / nullif(sum(qtd_beneficiarios), 0), 2) as igr
    from silver.igr
    group by competencia, cobertura
),
tr_mes as (
    select competencia,
           round(sum(numerador) * 100.0 / nullif(sum(denominador), 0), 2) as tr
    from silver.tr
    where natureza = 'Geral'
    group by competencia
)
select m.competencia,
       m.cobertura,
       m.igr,
       t.tr
from igr_mes m
left join tr_mes t on t.competencia = m.competencia;


-- 6. Comparação entre segmentos (modalidade e porte), por cobertura

drop table if exists gold.segmentos;
create table gold.segmentos as
select cobertura,
       modalidade,
       porte,
       count(*) as operadoras,
       round(sum(reclamacoes) * 100000.0 / nullif(sum(beneficiarios), 0), 2) as igr,
       round(sum(resolvidas) * 100.0 / nullif(sum(demandas), 0), 2) as tr
from gold.indicadores
where elegivel
group by cobertura, modalidade, porte;