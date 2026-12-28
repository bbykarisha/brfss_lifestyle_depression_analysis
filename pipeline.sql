-- Нормализация исходной базы данных и создание представлений

-- создаем базу для исходных данных
ATTACH IF NOT EXISTS 'data/brfss_original.duckdb' AS brfss_original;

-- загружаем исходную таблицу
CREATE OR REPLACE TABLE brfss_original.interview_data_full AS
SELECT survey_year,
       seqno,
       state_fips,
       state_name,
       interview_month,
       age_group,
       age_years,
       age_was_imputed,
       sex,
       race_ethnicity,
       education,
       income_group,
       height_m,
       weight_kg,
       bmi,
       bmi_category,
       exercise_past_30d,
       sleep_hours,
       sleeps_under_7h,
       general_health,
       physical_unhealthy_days_30d,
       mental_unhealthy_days_30d,
       diabetes,
       heart_disease_chd_or_mi,
       stroke,
       depressive_disorder,
       copd,
       current_asthma,
       smoking_status,
       current_ecig_user,
       any_alcohol_past_30d,
       drinks_per_week,
       binge_drinker,
       heavy_drinker,
       weight_llcpwt,
       design_ststr,
       design_psu
FROM read_parquet('data/brfss_2022_lifestyle.parquet');

-- создаем и подключаем базу для нормализованной схемы
ATTACH IF NOT EXISTS 'data/brfss_normalized.duckdb' AS brfss_normalized;
USE brfss_normalized;

-- удаляем представления и таблицы для повторных запусков
DROP VIEW IF EXISTS vw_h1_sleep;
DROP VIEW IF EXISTS vw_h2_sleep_activity;
DROP VIEW IF EXISTS vw_h3_smoking_combination;
DROP VIEW IF EXISTS vw_h4_risk_count;
DROP VIEW IF EXISTS vw_h4_model_data;
DROP VIEW IF EXISTS vw_brfss_wide;

DROP TABLE IF EXISTS lifestyle;
DROP TABLE IF EXISTS health_conditions;
DROP TABLE IF EXISTS health_status;
DROP TABLE IF EXISTS respondent_profile;
DROP TABLE IF EXISTS interview_responses;

DROP TABLE IF EXISTS ref_strata;
DROP TABLE IF EXISTS ref_states;

-- создаем 2 справочника

CREATE TABLE ref_states (
    state_fips SMALLINT PRIMARY KEY,
    state_name VARCHAR NOT NULL UNIQUE
);

CREATE TABLE ref_strata (
    stratum_id INTEGER PRIMARY KEY,
    design_ststr BIGINT NOT NULL UNIQUE,
    state_fips SMALLINT NOT NULL REFERENCES ref_states(state_fips)
);

-- создаем 5 основных таблиц

CREATE TABLE interview_responses (
    response_id INTEGER PRIMARY KEY,
    stratum_id INTEGER NOT NULL REFERENCES ref_strata(stratum_id),
    seqno BIGINT NOT NULL,
    interview_month SMALLINT,
    weight_llcpwt DOUBLE
);

CREATE TABLE respondent_profile (
    response_id INTEGER PRIMARY KEY REFERENCES interview_responses(response_id),
    age_years SMALLINT,
    age_was_imputed BOOLEAN,
    sex VARCHAR,
    race_ethnicity VARCHAR,
    education VARCHAR,
    income_group VARCHAR
);

CREATE TABLE health_status (
    response_id INTEGER PRIMARY KEY REFERENCES interview_responses(response_id),
    height_m DOUBLE,
    weight_kg DOUBLE,
    bmi DOUBLE,
    general_health VARCHAR,
    physical_unhealthy_days_30d SMALLINT,
    mental_unhealthy_days_30d SMALLINT
);

CREATE TABLE health_conditions (
    response_id INTEGER PRIMARY KEY REFERENCES interview_responses(response_id),
    diabetes VARCHAR,
    heart_disease_chd_or_mi BOOLEAN,
    stroke BOOLEAN,
    depressive_disorder BOOLEAN,
    copd BOOLEAN,
    current_asthma BOOLEAN
);

CREATE TABLE lifestyle (
    response_id INTEGER PRIMARY KEY REFERENCES interview_responses(response_id),
    sleep_hours SMALLINT,
    exercise_past_30d BOOLEAN,
    smoking_status VARCHAR,
    current_ecig_user BOOLEAN,
    any_alcohol_past_30d BOOLEAN,
    drinks_per_week DOUBLE,
    binge_drinker BOOLEAN,
    heavy_drinker BOOLEAN
);

-- заполняем справочники

INSERT INTO ref_states (state_fips, state_name)
SELECT DISTINCT state_fips, state_name
FROM brfss_original.interview_data_full;


WITH unique_strata AS (
    SELECT DISTINCT design_ststr, state_fips
    FROM brfss_original.interview_data_full
)
INSERT INTO ref_strata (stratum_id, design_ststr, state_fips)
SELECT ROW_NUMBER() OVER (ORDER BY design_ststr) AS stratum_id,
       design_ststr,
       state_fips
FROM unique_strata;

-- заполняем основные таблицы

INSERT INTO interview_responses (response_id, stratum_id, seqno, interview_month, weight_llcpwt)
SELECT ROW_NUMBER() OVER (ORDER BY d.state_fips, d.seqno),
       s.stratum_id,
       d.seqno,
       d.interview_month,
       d.weight_llcpwt
FROM brfss_original.interview_data_full AS d
JOIN ref_strata AS s ON d.design_ststr = s.design_ststr;


INSERT INTO respondent_profile (response_id, age_years, age_was_imputed, sex, race_ethnicity, 
                                education, income_group)
SELECT i.response_id,
       d.age_years,
       d.age_was_imputed,
       d.sex,
       d.race_ethnicity,
       d.education,
       d.income_group
FROM brfss_original.interview_data_full AS d
JOIN ref_strata AS st ON d.design_ststr = st.design_ststr
JOIN interview_responses AS i ON i.stratum_id = st.stratum_id AND i.seqno = d.seqno;


INSERT INTO health_status (response_id, height_m, weight_kg, bmi, general_health,
                           physical_unhealthy_days_30d, mental_unhealthy_days_30d)
SELECT i.response_id, 
       d.height_m,
       d.weight_kg,
       d.bmi,
       d.general_health,
       d.physical_unhealthy_days_30d,
       d.mental_unhealthy_days_30d
FROM brfss_original.interview_data_full AS d
JOIN ref_strata AS st ON d.design_ststr = st.design_ststr
JOIN interview_responses AS i ON i.stratum_id = st.stratum_id AND i.seqno = d.seqno;


INSERT INTO health_conditions (response_id, diabetes, heart_disease_chd_or_mi, stroke,
                               depressive_disorder, copd, current_asthma)
SELECT i.response_id,
       d.diabetes,
       d.heart_disease_chd_or_mi,
       d.stroke,
       d.depressive_disorder,
       d.copd,
       d.current_asthma
FROM brfss_original.interview_data_full AS d
JOIN ref_strata AS st ON d.design_ststr = st.design_ststr
JOIN interview_responses AS i ON i.stratum_id = st.stratum_id AND i.seqno = d.seqno;


INSERT INTO lifestyle (response_id, sleep_hours, exercise_past_30d, smoking_status,
                       current_ecig_user, any_alcohol_past_30d, drinks_per_week,
                       binge_drinker, heavy_drinker)
SELECT i.response_id,
       d.sleep_hours,
       d.exercise_past_30d,
       d.smoking_status,
       d.current_ecig_user,
       d.any_alcohol_past_30d,
       d.drinks_per_week,
       d.binge_drinker,
       d.heavy_drinker
FROM brfss_original.interview_data_full AS d
JOIN ref_strata AS st ON d.design_ststr = st.design_ststr
JOIN interview_responses AS i ON i.stratum_id = st.stratum_id AND i.seqno = d.seqno;

-- создаем представления

CREATE OR REPLACE VIEW vw_brfss_wide AS
SELECT i.response_id,
       i.seqno,
       st.state_fips,
       s.state_name,
       i.interview_month,
       CASE
           WHEN r.age_was_imputed THEN NULL
           WHEN r.age_years BETWEEN 18 AND 24 THEN '18-24'
           WHEN r.age_years >= 80 THEN '80+'
           ELSE CAST((r.age_years // 5) * 5 AS VARCHAR)
             || '-'
             || CAST((r.age_years // 5) * 5 + 4 AS VARCHAR)
       END AS age_group,
       r.age_years,
       r.age_was_imputed,
       r.sex,
       r.race_ethnicity,
       r.education,
       r.income_group,
       hs.height_m,
       hs.weight_kg,
       hs.bmi,
       CASE
           WHEN hs.bmi IS NULL THEN NULL
           WHEN hs.bmi < 18.5 THEN 'Underweight'
           WHEN hs.bmi < 25 THEN 'Normal weight'
           WHEN hs.bmi < 30 THEN 'Overweight'
           ELSE 'Obese'
       END AS bmi_category,
       l.exercise_past_30d,
       l.sleep_hours,
       hs.general_health,
       hs.physical_unhealthy_days_30d,
       hs.mental_unhealthy_days_30d,
       hc.diabetes,
       hc.heart_disease_chd_or_mi,
       hc.stroke,
       hc.depressive_disorder,
       hc.copd,
       hc.current_asthma,
       l.smoking_status,
       l.current_ecig_user,
       l.any_alcohol_past_30d,
       l.drinks_per_week,
       l.binge_drinker,
       l.heavy_drinker,
       i.weight_llcpwt,
       st.design_ststr
FROM interview_responses AS i
JOIN ref_strata AS st ON i.stratum_id = st.stratum_id
JOIN ref_states AS s ON st.state_fips = s.state_fips
JOIN respondent_profile AS r ON i.response_id = r.response_id
JOIN health_status AS hs ON i.response_id = hs.response_id
JOIN health_conditions AS hc ON i.response_id = hc.response_id
JOIN lifestyle AS l ON i.response_id = l.response_id;


CREATE OR REPLACE VIEW vw_h1_sleep AS
WITH sleep_categories AS (
    SELECT CASE
               WHEN l.sleep_hours < 7 THEN '< 7 hours'
               WHEN l.sleep_hours <= 8 THEN '7-8 hours'
               ELSE '> 8 hours'
           END AS sleep_category,
           hc.depressive_disorder,
           i.weight_llcpwt
    FROM interview_responses AS i
    JOIN health_conditions AS hc ON hc.response_id = i.response_id
    JOIN lifestyle AS l ON l.response_id = i.response_id
    WHERE l.sleep_hours IS NOT NULL AND hc.depressive_disorder IS NOT NULL
)
SELECT sleep_category,
       COUNT(*) AS respondents,
       COUNT(*) FILTER (WHERE depressive_disorder) AS depression_reports,
       ROUND(100.0 * AVG(CAST(depressive_disorder AS DOUBLE)), 2) AS depression_pct,
       ROUND(100.0 * SUM(CASE WHEN depressive_disorder THEN weight_llcpwt ELSE 0 END) / 
             NULLIF(SUM(weight_llcpwt), 0), 2) AS weighted_depression_pct
FROM sleep_categories
GROUP BY sleep_category;


CREATE OR REPLACE VIEW vw_h2_sleep_activity AS 
WITH sleep_activity_groups AS (
    SELECT CASE
               WHEN l.sleep_hours < 7 THEN '< 7 hours'
               WHEN l.sleep_hours <= 8 THEN '7-8 hours'
               ELSE '> 8 hours'
           END AS sleep_category,
           l.exercise_past_30d,
           hc.depressive_disorder,
           i.weight_llcpwt
    FROM interview_responses AS i
    JOIN lifestyle AS l ON l.response_id = i.response_id
    JOIN health_conditions AS hc ON hc.response_id = i.response_id
    WHERE l.sleep_hours IS NOT NULL AND l.exercise_past_30d IS NOT NULL AND hc.depressive_disorder IS NOT NULL
)
SELECT sleep_category,
       exercise_past_30d,
       COUNT(*) AS respondents,
       COUNT(*) FILTER (WHERE depressive_disorder) AS depression_reports,
       ROUND(100.0 * AVG(CAST(depressive_disorder AS DOUBLE)), 2) AS depression_pct,
       ROUND(100.0 * SUM( CASE WHEN depressive_disorder THEN weight_llcpwt ELSE 0 END) / 
             NULLIF(SUM(weight_llcpwt), 0), 2) AS weighted_depression_pct
FROM sleep_activity_groups
GROUP BY sleep_category, exercise_past_30d;


CREATE OR REPLACE VIEW vw_h3_smoking_combination AS
WITH smoking_groups AS (
    SELECT CASE
               WHEN l.smoking_status IN ('Current, every day', 'Current, some days') 
                    AND l.current_ecig_user THEN 'Both'
               WHEN l.smoking_status IN ('Current, every day', 'Current, some days') THEN 'Cigarettes only'
               WHEN l.current_ecig_user THEN 'E-cigarettes only'
               ELSE 'Neither currently'
           END AS smoking_group,
           hc.depressive_disorder,
           i.weight_llcpwt
    FROM interview_responses AS i
    JOIN lifestyle AS l ON l.response_id = i.response_id
    JOIN health_conditions AS hc ON hc.response_id = i.response_id
    WHERE l.smoking_status IS NOT NULL AND l.current_ecig_user IS NOT NULL AND hc.depressive_disorder IS NOT NULL
)
SELECT smoking_group,
       COUNT(*) AS respondents,
       COUNT(*) FILTER (WHERE depressive_disorder) AS depression_reports,
       ROUND(100.0 * AVG(CAST(depressive_disorder AS DOUBLE)), 2) AS depression_pct,
       ROUND(100.0 * SUM( CASE WHEN depressive_disorder THEN weight_llcpwt ELSE 0 END) / 
             NULLIF(SUM(weight_llcpwt), 0), 2) AS weighted_depression_pct
FROM smoking_groups
GROUP BY smoking_group;


CREATE OR REPLACE VIEW vw_h4_risk_count AS
WITH risk_factors AS (
    SELECT CAST(l.sleep_hours < 7 OR l.sleep_hours >= 9 AS INTEGER) + CAST(NOT l.exercise_past_30d AS INTEGER)
           + CAST(l.smoking_status IN ('Current, every day', 'Current, some days') OR l.current_ecig_user AS INTEGER)
           + CAST(l.binge_drinker AS INTEGER) AS risk_count,
           hc.depressive_disorder,
           i.weight_llcpwt
    FROM interview_responses AS i
    JOIN lifestyle AS l ON l.response_id = i.response_id
    JOIN health_conditions AS hc ON hc.response_id = i.response_id
    WHERE l.sleep_hours IS NOT NULL AND l.exercise_past_30d IS NOT NULL AND l.smoking_status IS NOT NULL
        AND l.current_ecig_user IS NOT NULL AND l.binge_drinker IS NOT NULL AND hc.depressive_disorder IS NOT NULL
)
SELECT risk_count,
       COUNT(*) AS respondents,
       COUNT(*) FILTER (WHERE depressive_disorder) AS depression_reports,
       ROUND(100.0 * AVG(CAST(depressive_disorder AS DOUBLE)), 2) AS depression_pct,
       ROUND(100.0 * SUM( CASE WHEN depressive_disorder THEN weight_llcpwt ELSE 0 END) / 
             NULLIF(SUM(weight_llcpwt), 0), 2) AS weighted_depression_pct
FROM risk_factors
GROUP BY risk_count;


CREATE OR REPLACE VIEW vw_h4_model_data AS
WITH prepared_data AS (
    SELECT
        CAST(hc.depressive_disorder AS INTEGER) AS depression,
        (
            CAST((l.sleep_hours < 7 OR l.sleep_hours >= 9)AS INTEGER) + 
            CAST(NOT l.exercise_past_30d AS INTEGER) + 
            CAST((l.smoking_status IN ('Current, every day', 'Current, some days') OR l.current_ecig_user) AS INTEGER) + 
            CAST(l.binge_drinker AS INTEGER)
        ) AS risk_count,
        i.weight_llcpwt AS weight,
        rp.age_years,
        COALESCE(rp.sex, 'Refused / Missing') AS sex,
        COALESCE(rp.race_ethnicity, 'Refused / Missing') AS race_ethnicity,
        COALESCE(rp.education, 'Refused / Missing') AS education,
        COALESCE(rp.income_group, 'Refused / Missing') AS income_group
    FROM interview_responses AS i
    INNER JOIN lifestyle AS l ON l.response_id = i.response_id
    INNER JOIN health_conditions AS hc ON hc.response_id = i.response_id
    INNER JOIN respondent_profile AS rp ON rp.response_id = i.response_id
    WHERE l.sleep_hours IS NOT NULL AND l.exercise_past_30d IS NOT NULL AND l.smoking_status IS NOT NULL
      AND l.current_ecig_user IS NOT NULL AND l.binge_drinker IS NOT NULL AND hc.depressive_disorder IS NOT NULL
      AND i.weight_llcpwt > 0 AND rp.age_years IS NOT NULL
)
SELECT risk_count,
       age_years,
       sex,
       race_ethnicity,
       education,
       income_group,
       COUNT(*) AS respondents,
       SUM(depression) AS cases,
       COUNT(*) - SUM(depression) AS non_cases,
       SUM(weight) AS total_weight,
       SUM(weight * depression) AS weighted_cases,
       SUM(weight * (1 - depression)) AS weighted_non_cases
FROM prepared_data
GROUP BY ALL;

-- экспорт аналитических витрин

COPY (SELECT sleep_category,
             respondents,
             depression_reports,
             depression_pct,
             weighted_depression_pct
      FROM vw_h1_sleep)
TO 'data/h1_sleep.parquet' (FORMAT PARQUET);

COPY (SELECT sleep_category,
             exercise_past_30d,
             respondents,
             depression_reports,
             depression_pct,
             weighted_depression_pct
      FROM vw_h2_sleep_activity)
TO 'data/h2_sleep_activity.parquet' (FORMAT PARQUET);

COPY (SELECT smoking_group,
             respondents,
             depression_reports,
             depression_pct,
             weighted_depression_pct
      FROM vw_h3_smoking_combination)
TO 'data/h3_smoking_combination.parquet' (FORMAT PARQUET);

COPY (SELECT risk_count,
             respondents,
             depression_reports,
             depression_pct,
             weighted_depression_pct
    FROM vw_h4_risk_count
)
TO 'data/h4_risk_count.parquet' (FORMAT PARQUET);

COPY (SELECT risk_count,
             age_years,
             sex,
             race_ethnicity,
             education,
             income_group,
             respondents,
             cases,
             non_cases,
             total_weight,
             weighted_cases,
             weighted_non_cases
    FROM vw_h4_model_data
)
TO 'data/h4_model_data.parquet' (FORMAT PARQUET);