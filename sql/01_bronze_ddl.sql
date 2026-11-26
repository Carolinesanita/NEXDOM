-- Criar schemas/camadas

CREATE SCHEMA IF NOT EXISTS bronze;
CREATE SCHEMA IF NOT EXISTS silver;
CREATE SCHEMA IF NOT EXISTS gold;



-- Criar base operadoras ativas 

DROP TABLE IF EXISTS bronze.cadop;
CREATE TABLE bronze.cadop (
    registro_operadora          TEXT,
    cnpj                        TEXT,
    razao_social                TEXT,
    nome_fantasia               TEXT,
    modalidade                  TEXT,
    logradouro                  TEXT,
    numero                      TEXT,
    complemento                 TEXT,
    bairro                      TEXT,
    cidade                      TEXT,
    uf                          TEXT,
    cep                         TEXT,
    ddd                         TEXT,
    telefone                    TEXT,
    fax                         TEXT,
    endereco_eletronico         TEXT,
    representante               TEXT,
    cargo_representante         TEXT,
    regiao_de_comercializacao   TEXT,
    data_registro_ans           TEXT,
    -- auditoria
    arquivo_origem              TEXT        DEFAULT 'Relatorio_cadop.csv',
    dt_carga                    TIMESTAMP   DEFAULT now()
);

 
-- Criar base índice geral de reclamações 

DROP TABLE IF EXISTS bronze.igr;
CREATE TABLE bronze.igr (
    registro_operadora          TEXT,
    razao_social                TEXT,
    cobertura                   TEXT,
    igr                         TEXT,   
    qtd_reclamacoes             TEXT,
    qtd_beneficiarios           TEXT,
    porte_operadora             TEXT,
    competencia                 TEXT,   
    competencia_beneficiario    TEXT,  
    dt_atualizacao              TEXT,
    -- auditoria
    arquivo_origem              TEXT        DEFAULT 'pda-023-igr.csv',
    dt_carga                    TIMESTAMP   DEFAULT now()
);


-- Criar base taxa de resolutividade 

DROP TABLE IF EXISTS bronze.tr;
CREATE TABLE bronze.tr (
    cd_registro_ans             TEXT,
    nm_razao_social             TEXT,
    tp_natureza                 TEXT,
    vl_tr                       TEXT,  
    nr_numerador                TEXT,
    nr_denominador              TEXT,
    cd_competencia              TEXT,  
    dt_atualizacao              TEXT,
    -- auditoria
    arquivo_origem              TEXT        DEFAULT 'pda-048-taxa_de_resolutividade.csv',
    dt_carga                    TIMESTAMP   DEFAULT now()
);