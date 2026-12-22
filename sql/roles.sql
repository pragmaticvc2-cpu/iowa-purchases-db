-- Групповые роли. Пароли принадлежат отдельным учётным записям вне репозитория.
DO $$
DECLARE r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['iowa_analyst','iowa_operator','iowa_auditor','iowa_admin'] LOOP
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname=r) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        ELSIF EXISTS (SELECT FROM pg_roles WHERE rolname=r AND
            (rolcanlogin OR rolsuper OR rolcreaterole OR rolcreatedb OR rolbypassrls OR rolreplication))
            OR EXISTS (SELECT FROM pg_auth_members WHERE member = to_regrole(r)) THEN
            RAISE EXCEPTION 'Имя % занято другой ролью', r;
        END IF;
    END LOOP;
END;
$$;
REVOKE ALL ON SCHEMA iowa FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA iowa FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA iowa FROM PUBLIC;
GRANT USAGE ON SCHEMA iowa TO iowa_analyst, iowa_operator, iowa_auditor, iowa_admin;
GRANT SELECT ON iowa.store, iowa.mv_store_month TO iowa_analyst;
GRANT SELECT (first_day, last_day) ON iowa.import_batch TO iowa_analyst;
GRANT EXECUTE ON FUNCTION iowa.store_net(text, date) TO iowa_analyst, iowa_admin;

GRANT SELECT ON iowa.v_operation, iowa.purchase_line, iowa.import_batch,
    iowa.store, iowa.store_site, iowa.product, iowa.vendor, iowa.category, iowa.town, iowa.county
    TO iowa_operator;
GRANT INSERT, UPDATE (ordered_on, bottles, amount_usd, liters) ON iowa.purchase_line TO iowa_operator;
GRANT SELECT ON iowa.audit_log, iowa.import_batch TO iowa_auditor;

GRANT SELECT ON ALL TABLES IN SCHEMA iowa TO iowa_admin;
GRANT INSERT, UPDATE, DELETE ON iowa.purchase_line TO iowa_admin;
GRANT MAINTAIN ON iowa.mv_store_month TO iowa_admin;
