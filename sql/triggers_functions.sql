-- На витрине отсутствие операций в месяце соответствует нулевому обороту.
-- NULL означает неизвестный код магазина или месяц вне опубликованного года.
CREATE FUNCTION iowa.store_net(p_store text, p_day date)
RETURNS numeric LANGUAGE plpgsql STABLE STRICT AS $$
DECLARE result numeric;
BEGIN
    IF NOT EXISTS (SELECT FROM iowa.store WHERE store_no = p_store)
       OR NOT EXISTS (SELECT FROM iowa.import_batch WHERE p_day BETWEEN first_day AND last_day)
    THEN RETURN NULL;
    END IF;
    SELECT net_usd INTO result FROM iowa.mv_store_month
    WHERE store_no = p_store AND month = date_trunc('month', p_day)::date;
    RETURN coalesce(result, 0);
END;
$$;

CREATE FUNCTION iowa.check_period() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM iowa.import_batch
        WHERE batch_id = NEW.batch_id AND NEW.ordered_on BETWEEN first_day AND last_day
    ) THEN
        RAISE EXCEPTION 'Дата % вне периода партии %', NEW.ordered_on, NEW.batch_id
            USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER check_line_period BEFORE INSERT OR UPDATE ON iowa.purchase_line
FOR EACH ROW EXECUTE FUNCTION iowa.check_period();

-- Писать в журнал может владелец функции. Оператор получает только права на позиции.
CREATE FUNCTION iowa.log_line() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    INSERT INTO iowa.audit_log (login_name, acting_role, operation, line_id, old_row, new_row)
    VALUES (session_user, coalesce(nullif(current_setting('role'), 'none'), session_user),
            TG_OP, coalesce(NEW.line_id, OLD.line_id), to_jsonb(OLD), to_jsonb(NEW));
    RETURN NULL;
END;
$$;
CREATE TRIGGER audit_line AFTER INSERT OR UPDATE OR DELETE ON iowa.purchase_line
FOR EACH ROW EXECUTE FUNCTION iowa.log_line();
