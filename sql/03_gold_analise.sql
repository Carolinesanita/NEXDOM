
-- 1. Operadoras
-- Operadoras antigas (fora do CADOP) não têm modalidade: viram "Não informada"

drop view if exists gold.dim_operadora;
create view gold.dim_operadora as
select registro_ans,
       razao_social,
       nome_fantasia,
       coalesce(modalidade, 'Não informada') as modalidade,
       uf,
       cidade,
       fl_ativa_cadop as ativa_no_cadastro
from silver.operadora;


-- 2. IGR: uma linha por operadora, cobertura e mês

drop view if exists gold.fato_igr;
create view gold.fato_igr as
select registro_ans,
       cobertura,
       competencia,
       porte_operadora as porte,
       qtd_reclamacoes as reclamacoes,
       qtd_beneficiarios as beneficiarios
from silver.igr;


-- 3. TR: uma linha por operadora e mês
-- Só a natureza Geral, que já soma Assistencial e Não Assistencial.

drop view if exists gold.fato_tr;
create view gold.fato_tr as
select t.registro_ans,
       t.competencia,
       t.numerador as resolvidas,
       t.denominador as demandas,
       coalesce(p.porte_operadora, 'Sem informação') as porte
from silver.tr t
left join (
    -- porte informado pela ANS na cobertura com mais beneficiários
    select distinct on (registro_ans, competencia)
           registro_ans, competencia, porte_operadora
    from silver.igr
    order by registro_ans, competencia, qtd_beneficiarios desc nulls last
) p on p.registro_ans = t.registro_ans
   and p.competencia = t.competencia
where t.natureza = 'Geral';


-- 4. Correlação de Spearman entre porte, IGR e TR, por cobertura
-- Período: jan/2015 a abr/2019 (único período  simultâneo em IGR e TR).
-- Só operadoras com média de pelo menos 1.000 beneficiários e 10 demandas.
-- Spearman = correlação calculada sobre as posições. Empates ficam com a posição média.

drop table if exists gold.correlacao;
create table gold.correlacao as
with igr as (
    select registro_ans,
           cobertura,
           avg(beneficiarios) as media_beneficiarios,
           sum(reclamacoes) * 100000.0 / nullif(sum(beneficiarios), 0) as igr
    from gold.fato_igr
    where competencia between '2015-01-01' and '2019-04-01'
    group by registro_ans, cobertura
),
tr as (
    select registro_ans,
           sum(demandas) as demandas,
           sum(resolvidas) * 100.0 / nullif(sum(demandas), 0) as tr
    from gold.fato_tr
    where competencia between '2015-01-01' and '2019-04-01'
    group by registro_ans
),
base as (
    select igr.cobertura, igr.media_beneficiarios, igr.igr, tr.tr
    from igr
    join tr on tr.registro_ans = igr.registro_ans
    where igr.media_beneficiarios >= 1000
      and tr.demandas >= 10
),
posicoes as (
    select cobertura,
           rank() over (partition by cobertura order by media_beneficiarios)
             + (count(*) over (partition by cobertura, media_beneficiarios) - 1) / 2.0 as pos_porte,
           rank() over (partition by cobertura order by igr)
             + (count(*) over (partition by cobertura, igr) - 1) / 2.0 as pos_igr,
           rank() over (partition by cobertura order by tr)
             + (count(*) over (partition by cobertura, tr) - 1) / 2.0 as pos_tr
    from base
)
select cobertura,
       count(*) as operadoras,
       round(corr(pos_porte, pos_igr)::numeric, 3) as porte_x_igr,
       round(corr(pos_porte, pos_tr)::numeric, 3) as porte_x_tr,
       round(corr(pos_igr, pos_tr)::numeric, 3) as igr_x_tr
from posicoes
group by cobertura;