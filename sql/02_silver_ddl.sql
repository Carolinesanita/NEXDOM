-- Cria as tabelas na camada Silver. Tabela irá receber as bases cadop, igr e tr tratadas e limpas do pentaho.

DROP TABLE IF EXISTS silver.operadora CASCADE;
CREATE TABLE silver.operadora (
    registro_ans        CHAR(6)     PRIMARY KEY,
    cnpj                TEXT,
    razao_social        TEXT,
    nome_fantasia       TEXT,
    modalidade          TEXT,
    uf                  CHAR(2),
    cidade              TEXT,
    numero              TEXT,
    cep                 TEXT,
    data_registro_ans   DATE,
    fl_ativa_cadop      BOOLEAN     DEFAULT TRUE,
    dt_carga            TIMESTAMP   DEFAULT now()
);

DROP TABLE IF EXISTS silver.igr CASCADE;
CREATE TABLE silver.igr (
    registro_ans                CHAR(6),
    razao_social                TEXT,
    cobertura                   TEXT,
    competencia                 DATE,
    igr                         NUMERIC(18,2),
    qtd_reclamacoes             INTEGER,
    qtd_beneficiarios           INTEGER,
    porte_operadora             TEXT,
    competencia_beneficiario    DATE,
    dt_atualizacao              DATE,
    dt_carga                    TIMESTAMP   DEFAULT now(),
    PRIMARY KEY (registro_ans, competencia, cobertura)
);

DROP TABLE IF EXISTS silver.tr CASCADE;
CREATE TABLE silver.tr (
    registro_ans        CHAR(6),
    razao_social        TEXT,
    natureza            TEXT,
    competencia         DATE,
    tr                  NUMERIC(9,2),
    numerador           INTEGER,
    denominador         INTEGER,
    dt_atualizacao      DATE,
    dt_carga            TIMESTAMP   DEFAULT now(),
    PRIMARY KEY (registro_ans, competencia, natureza)
);