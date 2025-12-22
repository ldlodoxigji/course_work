--
-- PostgreSQL database dump
--

\restrict BkY0T2MFk2IVa3Jvl4rjBauGBCLVuLzAgwiBIyG8pc8AceCenN2N4pYRlLAoB57

-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.6

-- Started on 2025-12-23 02:36:39

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 884 (class 1247 OID 18122)
-- Name: order_status_enum; Type: TYPE; Schema: public; Owner: postgres
--

CREATE TYPE public.order_status_enum AS ENUM (
    'Принят',
    'Готовится',
    'Готов к выдаче',
    'Завершен',
    'Отменен'
);


ALTER TYPE public.order_status_enum OWNER TO postgres;

--
-- TOC entry 266 (class 1255 OID 18371)
-- Name: create_order(integer, integer, text); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text DEFAULT NULL::text)
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_establishment_id INT := current_establishment_id();
  v_ok BOOLEAN;
BEGIN
  IF p_quantity <= 0 THEN
    RAISE EXCEPTION 'quantity должна быть > 0';
  END IF;

  v_ok := is_dish_available_for_establishment(v_establishment_id, p_dish_id);
  IF NOT v_ok THEN
    RAISE EXCEPTION 'Блюдо % недоступно в заведении %', p_dish_id, v_establishment_id;
  END IF;

  INSERT INTO order_personal(establishment_id, dish_id, quantity, custom_note)
  VALUES (v_establishment_id, p_dish_id, p_quantity, p_custom_note);
END;
$$;


ALTER PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text) OWNER TO postgres;

--
-- TOC entry 251 (class 1255 OID 18359)
-- Name: current_establishment_id(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.current_establishment_id() RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    AS $$
    SELECT aue.establishment_id
    FROM app_user_establishment aue
    WHERE aue.db_role_name = current_user
$$;


ALTER FUNCTION public.current_establishment_id() OWNER TO postgres;

--
-- TOC entry 250 (class 1255 OID 18320)
-- Name: get_manager_establishment(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.get_manager_establishment() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    AS $$
BEGIN
    RETURN 1;
END;
$$;


ALTER FUNCTION public.get_manager_establishment() OWNER TO postgres;

--
-- TOC entry 254 (class 1255 OID 18370)
-- Name: is_dish_available_for_establishment(integer, integer); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
  SELECT EXISTS (
    SELECT 1
    FROM menu m
    JOIN menu_content mc ON mc.menu_id = m.menu_id
    WHERE m.establishment_id = p_establishment_id
      AND mc.dish_id = p_dish_id
      AND mc.is_available = TRUE
  );
$$;


ALTER FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) OWNER TO postgres;

--
-- TOC entry 252 (class 1255 OID 18364)
-- Name: trg_employee_count_sync(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_employee_count_sync() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    UPDATE establishment
    SET employee_count = employee_count + 1
    WHERE establishment_id = NEW.establishment_id;

  ELSIF TG_OP = 'DELETE' THEN
    UPDATE establishment
    SET employee_count = GREATEST(employee_count - 1, 0)
    WHERE establishment_id = OLD.establishment_id;

  ELSIF TG_OP = 'UPDATE' THEN
    IF NEW.establishment_id IS DISTINCT FROM OLD.establishment_id THEN
      UPDATE establishment
      SET employee_count = GREATEST(employee_count - 1, 0)
      WHERE establishment_id = OLD.establishment_id;

      UPDATE establishment
      SET employee_count = employee_count + 1
      WHERE establishment_id = NEW.establishment_id;
    END IF;
  END IF;

  RETURN NULL;
END;
$$;


ALTER FUNCTION public.trg_employee_count_sync() OWNER TO postgres;

--
-- TOC entry 253 (class 1255 OID 18368)
-- Name: trg_writeoff_ingredients_on_order_complete(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.trg_writeoff_ingredients_on_order_complete() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
  r RECORD;
BEGIN
  -- Списываем ТОЛЬКО при переходе в "Завершен"
  IF (TG_OP = 'UPDATE')
     AND (OLD.status IS DISTINCT FROM 'Завершен')
     AND (NEW.status = 'Завершен') THEN

    FOR r IN
      SELECT di.ingredient_id, (di.quantity * NEW.quantity) AS need_qty
      FROM dish_ingredients di
      WHERE di.dish_id = NEW.dish_id
    LOOP
      -- проверка остатков
      IF (SELECT stock_quantity FROM ingredient WHERE ingredient_id = r.ingredient_id) < r.need_qty THEN
        RAISE EXCEPTION 'Недостаточно ингредиента % для списания. Нужно %, в наличии %',
          r.ingredient_id, r.need_qty,
          (SELECT stock_quantity FROM ingredient WHERE ingredient_id = r.ingredient_id);
      END IF;

      UPDATE ingredient
      SET stock_quantity = stock_quantity - r.need_qty
      WHERE ingredient_id = r.ingredient_id;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;


ALTER FUNCTION public.trg_writeoff_ingredients_on_order_complete() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 249 (class 1259 OID 18347)
-- Name: app_user_establishment; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.app_user_establishment (
    db_role_name text NOT NULL,
    establishment_id integer NOT NULL
);


ALTER TABLE public.app_user_establishment OWNER TO postgres;

--
-- TOC entry 228 (class 1259 OID 18192)
-- Name: category_of_dishes; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.category_of_dishes (
    category_id integer NOT NULL,
    name character varying(50) NOT NULL
);


ALTER TABLE public.category_of_dishes OWNER TO postgres;

--
-- TOC entry 227 (class 1259 OID 18191)
-- Name: category_of_dishes_category_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.category_of_dishes_category_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.category_of_dishes_category_id_seq OWNER TO postgres;

--
-- TOC entry 5115 (class 0 OID 0)
-- Dependencies: 227
-- Name: category_of_dishes_category_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.category_of_dishes_category_id_seq OWNED BY public.category_of_dishes.category_id;


--
-- TOC entry 218 (class 1259 OID 18134)
-- Name: city; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.city (
    city_id integer NOT NULL,
    name character varying(50) NOT NULL
);


ALTER TABLE public.city OWNER TO postgres;

--
-- TOC entry 217 (class 1259 OID 18133)
-- Name: city_city_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.city_city_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.city_city_id_seq OWNER TO postgres;

--
-- TOC entry 5118 (class 0 OID 0)
-- Dependencies: 217
-- Name: city_city_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.city_city_id_seq OWNED BY public.city.city_id;


--
-- TOC entry 235 (class 1259 OID 18234)
-- Name: ingredient; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ingredient (
    ingredient_id integer NOT NULL,
    name character varying(50) NOT NULL,
    supplier_id integer,
    stock_quantity integer DEFAULT 0
);


ALTER TABLE public.ingredient OWNER TO postgres;

--
-- TOC entry 233 (class 1259 OID 18227)
-- Name: supplier; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.supplier (
    supplier_id integer NOT NULL,
    company_name character varying(50) NOT NULL,
    phone character varying(20),
    email character varying(50)
);


ALTER TABLE public.supplier OWNER TO postgres;

--
-- TOC entry 246 (class 1259 OID 18334)
-- Name: cook_ingredients_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.cook_ingredients_view AS
 SELECT i.ingredient_id,
    i.name,
    i.stock_quantity,
    s.company_name AS supplier
   FROM (public.ingredient i
     LEFT JOIN public.supplier s ON ((i.supplier_id = s.supplier_id)));


ALTER VIEW public.cook_ingredients_view OWNER TO postgres;

--
-- TOC entry 230 (class 1259 OID 18199)
-- Name: dish; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.dish (
    dish_id integer NOT NULL,
    name character varying(100) NOT NULL,
    category_id integer,
    price integer NOT NULL,
    preparation_time interval
);


ALTER TABLE public.dish OWNER TO postgres;

--
-- TOC entry 220 (class 1259 OID 18141)
-- Name: establishment; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.establishment (
    establishment_id integer NOT NULL,
    name character varying(50) NOT NULL,
    address character varying(50) NOT NULL,
    postal_code character(6),
    phone character varying(15),
    email character varying(50),
    employee_count integer DEFAULT 0,
    city_id integer
);


ALTER TABLE public.establishment OWNER TO postgres;

--
-- TOC entry 239 (class 1259 OID 18256)
-- Name: order_personal; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.order_personal (
    order_id integer NOT NULL,
    establishment_id integer,
    dish_id integer,
    quantity integer NOT NULL,
    order_datetime timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    status public.order_status_enum DEFAULT 'Принят'::public.order_status_enum,
    custom_note text
);

ALTER TABLE ONLY public.order_personal FORCE ROW LEVEL SECURITY;


ALTER TABLE public.order_personal OWNER TO postgres;

--
-- TOC entry 245 (class 1259 OID 18329)
-- Name: cook_orders_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.cook_orders_view AS
 SELECT op.order_id,
    op.dish_id,
    d.name AS dish_name,
    op.quantity,
    op.order_datetime,
    op.status,
    op.custom_note,
    e.name AS establishment_name
   FROM ((public.order_personal op
     JOIN public.dish d ON ((op.dish_id = d.dish_id)))
     JOIN public.establishment e ON ((op.establishment_id = e.establishment_id)))
  WHERE (op.status = ANY (ARRAY['Принят'::public.order_status_enum, 'Готовится'::public.order_status_enum]))
  ORDER BY op.order_datetime;


ALTER VIEW public.cook_orders_view OWNER TO postgres;

--
-- TOC entry 229 (class 1259 OID 18198)
-- Name: dish_dish_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.dish_dish_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.dish_dish_id_seq OWNER TO postgres;

--
-- TOC entry 5128 (class 0 OID 0)
-- Dependencies: 229
-- Name: dish_dish_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.dish_dish_id_seq OWNED BY public.dish.dish_id;


--
-- TOC entry 242 (class 1259 OID 18300)
-- Name: dish_ingredients; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.dish_ingredients (
    dish_id integer NOT NULL,
    ingredient_id integer NOT NULL,
    quantity numeric(10,2) DEFAULT 1 NOT NULL,
    unit character varying(20) DEFAULT 'гр'::character varying
);


ALTER TABLE public.dish_ingredients OWNER TO postgres;

--
-- TOC entry 224 (class 1259 OID 18161)
-- Name: employee; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.employee (
    employee_id integer NOT NULL,
    last_name character varying(19) NOT NULL,
    first_name character varying(19) NOT NULL,
    middle_name character varying(20),
    position_id integer,
    establishment_id integer,
    date_of_birth date,
    phone character varying(20),
    email character varying(50),
    salary integer,
    hire_date date,
    experience interval,
    brief_info text
);


ALTER TABLE public.employee OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 18160)
-- Name: employee_employee_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.employee_employee_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.employee_employee_id_seq OWNER TO postgres;

--
-- TOC entry 5132 (class 0 OID 0)
-- Dependencies: 223
-- Name: employee_employee_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.employee_employee_id_seq OWNED BY public.employee.employee_id;


--
-- TOC entry 219 (class 1259 OID 18140)
-- Name: establishment_establishment_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.establishment_establishment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.establishment_establishment_id_seq OWNER TO postgres;

--
-- TOC entry 5134 (class 0 OID 0)
-- Dependencies: 219
-- Name: establishment_establishment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.establishment_establishment_id_seq OWNED BY public.establishment.establishment_id;


--
-- TOC entry 234 (class 1259 OID 18233)
-- Name: ingredient_ingredient_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.ingredient_ingredient_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.ingredient_ingredient_id_seq OWNER TO postgres;

--
-- TOC entry 5136 (class 0 OID 0)
-- Dependencies: 234
-- Name: ingredient_ingredient_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.ingredient_ingredient_id_seq OWNED BY public.ingredient.ingredient_id;


--
-- TOC entry 244 (class 1259 OID 18325)
-- Name: manager_establishment_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.manager_establishment_view AS
 SELECT establishment_id,
    name,
    address,
    postal_code,
    phone,
    email,
    employee_count,
    city_id
   FROM public.establishment
  WHERE (establishment_id = public.get_manager_establishment());


ALTER VIEW public.manager_establishment_view OWNER TO postgres;

--
-- TOC entry 243 (class 1259 OID 18321)
-- Name: manager_orders_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.manager_orders_view AS
 SELECT order_id,
    establishment_id,
    dish_id,
    quantity,
    order_datetime,
    status,
    custom_note
   FROM public.order_personal
  WHERE (establishment_id = public.get_manager_establishment());


ALTER VIEW public.manager_orders_view OWNER TO postgres;

--
-- TOC entry 226 (class 1259 OID 18180)
-- Name: menu; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.menu (
    menu_id integer NOT NULL,
    establishment_id integer,
    name character varying(50) NOT NULL
);


ALTER TABLE public.menu OWNER TO postgres;

--
-- TOC entry 231 (class 1259 OID 18210)
-- Name: menu_content; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.menu_content (
    dish_id integer NOT NULL,
    menu_id integer NOT NULL,
    is_available boolean DEFAULT true
);


ALTER TABLE public.menu_content OWNER TO postgres;

--
-- TOC entry 225 (class 1259 OID 18179)
-- Name: menu_menu_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.menu_menu_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.menu_menu_id_seq OWNER TO postgres;

--
-- TOC entry 5142 (class 0 OID 0)
-- Dependencies: 225
-- Name: menu_menu_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.menu_menu_id_seq OWNED BY public.menu.menu_id;


--
-- TOC entry 238 (class 1259 OID 18255)
-- Name: order_personal_order_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.order_personal_order_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.order_personal_order_id_seq OWNER TO postgres;

--
-- TOC entry 5144 (class 0 OID 0)
-- Dependencies: 238
-- Name: order_personal_order_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.order_personal_order_id_seq OWNED BY public.order_personal.order_id;


--
-- TOC entry 241 (class 1259 OID 18277)
-- Name: order_special_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.order_special_requests (
    order_special_id integer NOT NULL,
    order_id integer,
    dish_id integer,
    request_id integer
);


ALTER TABLE public.order_special_requests OWNER TO postgres;

--
-- TOC entry 240 (class 1259 OID 18276)
-- Name: order_special_requests_order_special_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.order_special_requests_order_special_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.order_special_requests_order_special_id_seq OWNER TO postgres;

--
-- TOC entry 5147 (class 0 OID 0)
-- Dependencies: 240
-- Name: order_special_requests_order_special_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.order_special_requests_order_special_id_seq OWNED BY public.order_special_requests.order_special_id;


--
-- TOC entry 222 (class 1259 OID 18154)
-- Name: position; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public."position" (
    position_id integer NOT NULL,
    name character varying(50) NOT NULL
);


ALTER TABLE public."position" OWNER TO postgres;

--
-- TOC entry 221 (class 1259 OID 18153)
-- Name: position_position_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.position_position_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.position_position_id_seq OWNER TO postgres;

--
-- TOC entry 5150 (class 0 OID 0)
-- Dependencies: 221
-- Name: position_position_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.position_position_id_seq OWNED BY public."position".position_id;


--
-- TOC entry 237 (class 1259 OID 18247)
-- Name: special_requests; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.special_requests (
    request_id integer NOT NULL,
    name character varying(50) NOT NULL
);


ALTER TABLE public.special_requests OWNER TO postgres;

--
-- TOC entry 236 (class 1259 OID 18246)
-- Name: special_requests_request_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.special_requests_request_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.special_requests_request_id_seq OWNER TO postgres;

--
-- TOC entry 5153 (class 0 OID 0)
-- Dependencies: 236
-- Name: special_requests_request_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.special_requests_request_id_seq OWNED BY public.special_requests.request_id;


--
-- TOC entry 232 (class 1259 OID 18226)
-- Name: supplier_supplier_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.supplier_supplier_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.supplier_supplier_id_seq OWNER TO postgres;

--
-- TOC entry 5155 (class 0 OID 0)
-- Dependencies: 232
-- Name: supplier_supplier_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.supplier_supplier_id_seq OWNED BY public.supplier.supplier_id;


--
-- TOC entry 247 (class 1259 OID 18338)
-- Name: waiter_menu_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.waiter_menu_view AS
 SELECT d.dish_id,
    d.name AS dish_name,
    d.price,
    d.preparation_time,
    cd.name AS category,
    mc.is_available,
    m.name AS menu_name
   FROM (((public.dish d
     JOIN public.category_of_dishes cd ON ((d.category_id = cd.category_id)))
     JOIN public.menu_content mc ON ((d.dish_id = mc.dish_id)))
     JOIN public.menu m ON ((mc.menu_id = m.menu_id)))
  WHERE (mc.is_available = true);


ALTER VIEW public.waiter_menu_view OWNER TO postgres;

--
-- TOC entry 248 (class 1259 OID 18343)
-- Name: waiter_orders_view; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.waiter_orders_view AS
 SELECT order_id,
    dish_id,
    quantity,
    order_datetime,
    status,
    custom_note
   FROM public.order_personal
  WHERE (status <> ALL (ARRAY['Завершен'::public.order_status_enum, 'Отменен'::public.order_status_enum]))
  ORDER BY order_datetime DESC;


ALTER VIEW public.waiter_orders_view OWNER TO postgres;

--
-- TOC entry 4851 (class 2604 OID 18195)
-- Name: category_of_dishes category_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.category_of_dishes ALTER COLUMN category_id SET DEFAULT nextval('public.category_of_dishes_category_id_seq'::regclass);


--
-- TOC entry 4845 (class 2604 OID 18137)
-- Name: city city_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.city ALTER COLUMN city_id SET DEFAULT nextval('public.city_city_id_seq'::regclass);


--
-- TOC entry 4852 (class 2604 OID 18202)
-- Name: dish dish_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish ALTER COLUMN dish_id SET DEFAULT nextval('public.dish_dish_id_seq'::regclass);


--
-- TOC entry 4849 (class 2604 OID 18164)
-- Name: employee employee_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.employee ALTER COLUMN employee_id SET DEFAULT nextval('public.employee_employee_id_seq'::regclass);


--
-- TOC entry 4846 (class 2604 OID 18144)
-- Name: establishment establishment_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.establishment ALTER COLUMN establishment_id SET DEFAULT nextval('public.establishment_establishment_id_seq'::regclass);


--
-- TOC entry 4855 (class 2604 OID 18237)
-- Name: ingredient ingredient_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ingredient ALTER COLUMN ingredient_id SET DEFAULT nextval('public.ingredient_ingredient_id_seq'::regclass);


--
-- TOC entry 4850 (class 2604 OID 18183)
-- Name: menu menu_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu ALTER COLUMN menu_id SET DEFAULT nextval('public.menu_menu_id_seq'::regclass);


--
-- TOC entry 4858 (class 2604 OID 18259)
-- Name: order_personal order_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_personal ALTER COLUMN order_id SET DEFAULT nextval('public.order_personal_order_id_seq'::regclass);


--
-- TOC entry 4861 (class 2604 OID 18280)
-- Name: order_special_requests order_special_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests ALTER COLUMN order_special_id SET DEFAULT nextval('public.order_special_requests_order_special_id_seq'::regclass);


--
-- TOC entry 4848 (class 2604 OID 18157)
-- Name: position position_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public."position" ALTER COLUMN position_id SET DEFAULT nextval('public.position_position_id_seq'::regclass);


--
-- TOC entry 4857 (class 2604 OID 18250)
-- Name: special_requests request_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.special_requests ALTER COLUMN request_id SET DEFAULT nextval('public.special_requests_request_id_seq'::regclass);


--
-- TOC entry 4854 (class 2604 OID 18230)
-- Name: supplier supplier_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.supplier ALTER COLUMN supplier_id SET DEFAULT nextval('public.supplier_supplier_id_seq'::regclass);


--
-- TOC entry 5100 (class 0 OID 18347)
-- Dependencies: 249
-- Data for Name: app_user_establishment; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.app_user_establishment (db_role_name, establishment_id) FROM stdin;
\.


--
-- TOC entry 5085 (class 0 OID 18192)
-- Dependencies: 228
-- Data for Name: category_of_dishes; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.category_of_dishes (category_id, name) FROM stdin;
1	Бургеры
2	Картофель и закуски
3	Наггетсы и стрипсы
4	Напитки
5	Десерты
6	Завтраки
7	Комбо-наборы
8	Детское меню
9	Салаты
10	Кофе и чай
11	Сезонные предложения
12	Новинки
13	Ограниченная серия
14	Акционные наборы
\.


--
-- TOC entry 5075 (class 0 OID 18134)
-- Dependencies: 218
-- Data for Name: city; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.city (city_id, name) FROM stdin;
1	Москва
2	Санкт-Петербург
3	Ярославль
4	Калининград
\.


--
-- TOC entry 5087 (class 0 OID 18199)
-- Dependencies: 230
-- Data for Name: dish; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.dish (dish_id, name, category_id, price, preparation_time) FROM stdin;
1	Гамбургер	1	129	00:03:00
2	Чизбургер	1	149	00:03:00
3	Дабл Чизбургер	1	249	00:04:00
4	Чикенбургер	1	169	00:03:20
5	Фишбургер	1	189	00:03:40
6	Вегетарианский бургер	1	199	00:03:30
7	Картофель фри маленький	2	99	00:03:00
8	Картофель фри средний	2	149	00:03:00
9	Картофель фри большой	2	199	00:03:00
10	Картофель по-деревенски	2	169	00:04:00
11	Луковые кольца	2	179	00:03:20
12	Сырные палочки	2	189	00:03:30
13	Куриные наггетсы (6 шт)	3	169	00:04:00
14	Куриные наггетсы (9 шт)	3	229	00:04:00
15	Куриные наггетсы (12 шт)	3	289	00:04:00
16	Куриные стрипсы (3 шт)	3	199	00:05:00
17	Куриные стрипсы (5 шт)	3	299	00:05:00
18	Попкорн chicken	3	179	00:03:20
19	Coca-Cola 0.5л	4	119	00:00:30
20	Coca-Cola 1л	4	169	00:00:30
21	Fanta 0.5л	4	119	00:00:30
22	Sprite 0.5л	4	119	00:00:30
23	Сок апельсиновый 0.33л	4	139	00:00:30
24	Вода без газа 0.5л	4	89	00:00:30
25	Молочный коктейль ванильный	4	199	00:02:30
26	Молочный коктейль шоколадный	4	199	00:02:30
27	Мороженое ванильное	5	89	00:01:00
28	Мороженое шоколадное	5	89	00:01:00
29	Пирожок с вишней	5	79	00:02:00
30	Пирожок с яблоком	5	79	00:02:00
31	Пончик глазированный	5	99	00:01:30
32	Маффин шоколадный	5	129	00:01:30
33	Чизкейк Нью-Йорк	5	189	00:01:00
34	Завтрак: Бургер с яйцом	6	199	00:03:00
35	Завтрак: Блинчики с вареньем	6	169	00:04:00
36	Завтрак: Овсяная каша с ягодами	6	149	00:03:00
37	Завтрак: Сэндвич с ветчиной и сыром	6	179	00:02:30
38	Завтрак: Кофе + круассан	6	229	00:02:00
39	Комбо №1: Гамбургер + картофель фри + Coca-Cola	7	349	00:05:00
40	Комбо №2: Чизбургер + картофель фри + Coca-Cola	7	379	00:05:00
41	Комбо №3: Чикенбургер + наггетсы + Fanta	7	429	00:05:20
42	Комбо №4: Дабл Чизбургер + картофель по-деревенски + Sprite	7	499	00:05:40
43	Детское комбо	7	299	00:04:00
44	Детский бургер	8	149	00:03:00
45	Детские наггетсы (4 шт)	8	139	00:03:20
46	Детский картофель фри	8	99	00:03:00
47	Детский сок 0.2л	8	89	00:00:30
48	Детская игрушка	8	0	00:00:30
49	Салат Цезарь с курицей	9	249	00:05:00
50	Салат греческий	9	229	00:04:00
51	Салат овощной	9	189	00:03:00
52	Салат с тунцом	9	269	00:04:00
53	Кофе американо	10	129	00:02:00
54	Кофе капучино	10	169	00:02:30
55	Кофе латте	10	179	00:02:30
56	Чай черный	10	89	00:01:30
57	Чай зеленый	10	89	00:01:30
58	Горячий шоколад	10	189	00:02:00
59	Летний ягодный лимонад	11	199	00:02:00
60	Осенний тыквенный латте	11	219	00:02:30
61	Зимний глинтвейн безалкогольный	11	189	00:03:00
62	Весенний салат с редисом	11	239	00:04:00
63	Бургер с беконом и сыром чеддер	12	299	00:04:00
64	Картофель фри со специями	12	179	00:03:00
65	Куриные крылышки BBQ	12	329	00:06:00
66	Ягодный чизкейк	12	219	00:01:00
67	Бургер Острый как чили	13	279	00:04:00
68	Черный бургер с углем	13	329	00:04:00
69	Картофель фри с трюфельным маслом	13	299	00:03:00
70	Золотой молочный коктейль	13	399	00:02:30
71	Семейный набор (4 персоны)	14	1299	00:07:00
72	Набор для друзей	14	899	00:06:00
73	Студенческий обед	14	299	00:04:00
74	Бизнес-ланч	14	399	00:05:00
\.


--
-- TOC entry 5099 (class 0 OID 18300)
-- Dependencies: 242
-- Data for Name: dish_ingredients; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.dish_ingredients (dish_id, ingredient_id, quantity, unit) FROM stdin;
1	1	1.00	шт
1	22	1.00	шт
1	28	1.00	порц
1	10	2.00	ломт
1	9	2.00	ломт
1	11	1.00	лист
1	29	1.00	порц
1	30	1.00	порц
2	1	1.00	шт
2	22	1.00	шт
2	27	1.00	ломт
2	10	2.00	ломт
2	9	2.00	ломт
2	11	1.00	лист
2	29	1.00	порц
2	30	1.00	порц
7	6	100.00	г
7	33	5.00	г
7	38	10.00	мл
13	3	6.00	шт
13	38	50.00	мл
19	17	50.00	мл
19	20	450.00	мл
19	44	10.00	г
27	36	80.00	г
27	42	10.00	г
46	2	150.00	г
46	11	50.00	г
46	27	30.00	г
46	29	20.00	мл
46	31	20.00	мл
55	41	20.00	г
55	20	200.00	мл
36	1	1.00	шт
36	6	100.00	г
36	17	50.00	мл
36	20	450.00	мл
6	22	1.00	шт
6	9	3.00	ломт
6	11	2.00	лист
6	8	20.00	г
6	29	1.00	порц
6	30	1.00	порц
25	15	300.00	мл
25	42	50.00	г
25	45	20.00	мл
31	1	1.00	шт
31	22	1.00	шт
31	46	1.00	шт
31	27	1.00	ломт
31	29	1.00	порц
41	1	1.00	шт
41	22	0.50	шт
41	27	1.00	ломт
41	29	0.50	порц
\.


--
-- TOC entry 5081 (class 0 OID 18161)
-- Dependencies: 224
-- Data for Name: employee; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.employee (employee_id, last_name, first_name, middle_name, position_id, establishment_id, date_of_birth, phone, email, salary, hire_date, experience, brief_info) FROM stdin;
1	Иванов	Алексей	Петрович	1	1	1980-03-15	+7(916)123-45-67	a.ivanov1@vkysnoitochka.ru	110000	2019-06-10	12 years	Управляющий с опытом в сетевом ресторане.
2	Смирнова	Мария	Игоревна	2	1	1992-07-22	+7(925)234-56-78	m.smirnova1@vkysnoitochka.ru	65000	2021-11-05	5 years	Старший администратор.
3	Кузнецов	Дмитрий	Сергеевич	4	1	1988-11-30	+7(903)345-67-89	d.kuznetsov1@vkysnoitochka.ru	58000	2022-03-14	8 years	Менеджер вечерней смены.
4	Петрова	Анна	Дмитриевна	4	1	1995-05-10	+7(916)456-78-90	a.petrova1@vkysnoitochka.ru	56000	2022-08-21	3 years	Менеджер утренней смены.
5	Соколов	Иван	Алексеевич	6	1	1990-12-05	+7(926)567-89-01	i.sokolov1@vkysnoitochka.ru	52000	2020-09-10	9 years	Старший повар.
6	Михайлова	Елена	Владимировна	7	1	1993-09-18	+7(905)678-90-12	e.mikhailova1@vkysnoitochka.ru	48000	2021-02-15	3 years	Кассир-операционист.
7	Новиков	Максим	Олегович	8	1	1998-02-28	+7(915)789-01-23	m.novikov1@vkysnoitochka.ru	42000	2023-05-30	1 year	Официант.
8	Федорова	Ольга	Андреевна	9	1	1975-06-12	+7(903)890-12-34	o.fedorova1@vkysnoitochka.ru	40000	2020-04-01	1 year	Уборщик-клинер.
9	Морозов	Андрей	Николаевич	6	1	1987-04-20	+7(926)901-23-45	a.morozov1@vkysnoitochka.ru	50000	2021-07-22	2 years	Повар линии сборки.
10	Волкова	Татьяна	Сергеевна	7	1	1996-08-14	+7(916)012-34-56	t.volkova1@vkysnoitochka.ru	47000	2023-10-11	1 year	Кассир.
11	Калинин	Артем	Валерьевич	8	1	1999-11-05	+7(925)112-34-56	a.kalinin1@vkysnoitochka.ru	41000	2024-01-15	00:00:00	Официант на подработке.
12	Савельева	Дарья	Романовна	5	1	1997-03-30	+7(903)212-34-56	d.savelyeva1@vkysnoitochka.ru	45000	2022-12-05	2 years	Бариста (Готовит напитки).
13	Григорьев	Сергей	Викторович	1	2	1978-11-25	+7(925)123-45-67	s.grigoriev2@vkysnoitochka.ru	108000	2020-08-14	16 years	Управляющий, ранее работал в McDonald`s.
14	Белова	Ксения	Анатольевна	3	2	1990-01-30	+7(903)234-56-78	k.belova2@vkysnoitochka.ru	70000	2022-05-09	6 years	HR-менеджер на 3 заведения.
15	Киселев	Павел	Иванович	4	2	1991-03-17	+7(916)345-67-89	p.kiselev2@vkysnoitochka.ru	57000	2021-01-12	7 years	Менеджер смены, карьерный рост с кассира.
16	Зайцева	Ирина	Павловна	7	2	1994-07-08	+7(926)456-78-90	i.zaitseva2@vkysnoitochka.ru	49000	2022-03-25	2 years	Кассир, лучшие показатели по апсейлу.
17	Гусев	Роман	Денисович	8	2	1999-12-19	+7(905)567-89-01	r.gusev2@vkysnoitochka.ru	43000	2023-08-10	00:00:00	Официант, студент.
18	Титова	Надежда	Борисовна	9	2	1970-09-05	+7(915)678-90-12	n.titova2@vkysnoitochka.ru	41000	2019-10-30	5 years	Уборщица, работает на 1.5 ставки.
19	Алексеев	Виктор	Станиславович	6	2	1985-05-22	+7(903)789-01-23	v.alekseev2@vkysnoitochka.ru	54000	2021-11-11	1 year	Повар, отвечает за фритюр.
20	Орлова	Светлана	Геннадьевна	7	2	1997-04-03	+7(916)890-12-34	s.orlova2@vkysnoitochka.ru	48000	2023-07-19	2 years	Кассир.
21	Лебедев	Георгий	Романович	8	2	1996-06-15	+7(926)901-23-45	g.lebedev2@vkysnoitochka.ru	44000	2023-09-01	00:00:00	Официант.
22	Егорова	Алиса	Витальевна	5	2	1995-10-28	+7(925)012-34-56	a.egorova2@vkysnoitochka.ru	46000	2022-06-20	3 years	Бариста.
23	Фомин	Илья	Алексеевич	6	2	1993-08-11	+7(905)112-23-45	i.fomin2@vkysnoitochka.ru	51000	2022-04-14	3 years	Повар гриля.
24	Щербакова	Валерия	Михайловна	2	2	1992-12-01	+7(916)223-34-45	v.shcherbakova2@vkysnoitochka.ru	60000	2021-09-10	8 years	Администратор, отвечает за кассовую дисциплину.
25	Соловьев	Владимир	Аркадьевич	1	3	1982-04-12	+7(925)345-67-89	v.soloviev4@vkysnoitochka.ru	105000	2021-03-15	10 years	Управляющий.
26	Воробьева	Алина	Романовна	2	3	1994-08-27	+7(903)456-78-90	a.vorobyeva4@vkysnoitochka.ru	60000	2022-10-08	6 years	Администратор.
27	Галкин	Марат	Рустамович	4	3	1990-12-03	+7(916)567-89-01	m.galkin4@vkysnoitochka.ru	55000	2022-02-20	4 years	Менеджер смены.
28	Максимова	Виктория	Андреевна	6	3	1996-05-14	+7(926)678-90-12	v.maximova4@vkysnoitochka.ru	48000	2023-04-12	3 years	Повар.
29	Суханов	Григорий	Ильич	7	3	1997-07-08	+7(905)789-01-23	g.sukhanov4@vkysnoitochka.ru	46000	2023-08-25	2 years	Кассир.
30	Овчинникова	Яна	Валерьевна	8	3	2001-03-22	+7(915)890-12-34	y.ovchinnikova4@vkysnoitochka.ru	39000	2024-02-10	00:00:00	Официант.
31	Жуков	Аркадий	Николаевич	9	3	1965-11-05	+7(903)901-23-45	a.zhukov4@vkysnoitochka.ru	38000	2020-12-01	3 years	Уборщик, работает ночью.
32	Третьякова	Снежана	Денисовна	5	3	1998-09-19	+7(916)012-34-56	s.tretyakova4@vkysnoitochka.ru	44000	2023-10-01	1 year	Бариста.
33	Самойлов	Константин	Витальевич	6	3	1989-06-07	+7(925)112-23-34	k.samoylov4@vkysnoitochka.ru	50000	2022-07-14	3 years	Повар.
34	Гордеева	Ульяна	Львовна	7	3	1993-10-31	+7(905)223-34-45	u.gordeeva4@vkysnoitochka.ru	47000	2022-11-05	3 years	Кассир.
35	Комиссаров	Давид	Леонидович	1	4	1989-03-08	+7(916)901-23-45	d.komissarov10@vkysnoitochka.ru	92000	2023-09-01	6 years	Управляющий нового заведения.
36	Лобова	Каролина	Артуровна	2	4	1995-11-21	+7(903)012-34-56	k.lobova10@vkysnoitochka.ru	54000	2023-10-10	9 years	Администратор (открывала точку).
37	Кудрявцев	Платон	Григорьевич	4	4	1993-08-07	+7(926)123-45-67	p.kudryavtsev10@vkysnoitochka.ru	50000	2023-10-10	5 years	Менеджер смены.
38	Шубина	Алиса	Вячеславовна	6	4	1997-02-14	+7(905)234-56-78	a.shubina10@vkysnoitochka.ru	45000	2023-10-15	2 years	Повар.
39	Тихомиров	Гордей	Семенович	7	4	2000-07-30	+7(915)345-67-89	g.tikhomirov10@vkysnoitochka.ru	42000	2023-10-15	00:00:00	Кассир.
40	Фокина	Милана	Ильдаровна	8	4	2001-09-12	+7(903)456-78-90	m.fokina10@vkysnoitochka.ru	35000	2023-11-20	00:00:00	Официант.
41	Столяров	Прохор	Васильевич	9	4	1977-12-04	+7(916)567-89-01	p.stolyarov10@vkysnoitochka.ru	37000	2023-10-01	3 years	Уборщик.
42	Тихонов	Артем	Геннадьевич	1	5	1986-09-28	+7(916)456-78-90	a.tikhonov5@vkysnoitochka.ru	102000	2020-07-19	11 years	Управляющий.
43	Субботина	Лидия	Павловна	2	5	1991-01-17	+7(903)567-89-01	l.subbotina5@vkysnoitochka.ru	59000	2021-12-03	6 years	Администратор.
44	Ермаков	Вадим	Семенович	4	5	1984-07-25	+7(926)678-90-12	v.ermakov5@vkysnoitochka.ru	56000	2021-09-10	4 years	Менеджер смены.
45	Масленникова	Регина	Ильдаровна	6	5	1995-12-08	+7(905)789-01-23	r.maslennikova5@vkysnoitochka.ru	49000	2022-08-22	4 years	Повар.
46	Носков	Ярослав	Владимирович	7	5	1999-04-02	+7(915)890-12-34	y.noskov5@vkysnoitochka.ru	45000	2023-06-14	1 year	Кассир.
47	Прохорова	Диана	Алексеевна	8	5	2000-06-18	+7(903)901-23-45	d.prokhorova5@vkysnoitochka.ru	38000	2023-12-28	00:00:00	Официант.
48	Симонов	Руслан	Рамилевич	9	5	1978-03-11	+7(916)012-34-56	r.simonov5@vkysnoitochka.ru	39500	2021-05-05	1 year	Уборщик.
49	Крылова	Агата	Станиславовна	5	5	1997-07-21	+7(925)123-45-67	a.krylova5@vkysnoitochka.ru	43000	2023-03-03	2 years	Бариста.
50	Большаков	Тимур	Олегович	6	5	1992-11-30	+7(905)234-56-78	t.bolshakov5@vkysnoitochka.ru	51000	2022-01-17	3 years	Повар.
51	Лобанова	Кира	Юрьевна	7	5	1994-02-25	+7(915)345-67-89	k.lobanova5@vkysnoitochka.ru	48000	2022-10-10	4 years	Кассир.
52	Фролов	Николай	Александрович	1	6	1983-08-11	+7(916)234-56-78	n.frolov3@vkysnoitochka.ru	112000	2018-02-28	7 years	Управляющий, развивает команду.
53	Семенова	Юлия	Вадимовна	2	6	1989-12-14	+7(903)345-67-89	y.semenova3@vkysnoitochka.ru	63000	2020-04-17	9 years	Администратор.
54	Ковалев	Анатолий	Михайлович	4	6	1979-01-23	+7(926)456-78-90	a.kovalev3@vkysnoitochka.ru	59000	2021-05-05	6 years	Менеджер смены, наставник.
55	Данилова	Вероника	Олеговна	5	6	1994-02-17	+7(905)567-89-01	v.danilova3@vkysnoitochka.ru	47000	2023-01-22	2 years	Бариста.
56	Медведев	Станислав	Юрьевич	6	6	1991-06-09	+7(915)678-90-12	s.medvedev3@vkysnoitochka.ru	53000	2022-07-30	6 years	Повар.
57	Кузьмина	Анастасия	Вячеславовна	7	6	1995-11-11	+7(903)789-01-23	a.kuzmina3@vkysnoitochka.ru	50000	2022-09-15	2 years	Старший кассир.
58	Борисов	Кирилл	Андреевич	8	6	2000-04-25	+7(916)890-12-34	k.borisov3@vkysnoitochka.ru	40000	2024-03-01	00:00:00	Официант.
59	Колесникова	Галина	Викторовна	9	6	1972-07-03	+7(926)901-23-45	g.kolesnikova3@vkysnoitochka.ru	39000	2020-11-20	3 years	Уборщик.
60	Тарасов	Евгений	Олегович	6	6	1988-10-19	+7(925)012-34-56	e.tarasov3@vkysnoitochka.ru	52000	2021-12-10	3 years	Повар.
61	Комарова	Людмила	Федоровна	7	6	1987-05-30	+7(905)122-33-44	l.komarova3@vkysnoitochka.ru	49000	2022-05-18	3 years	Кассир.
62	Анисимов	Денис	Владимирович	8	6	1998-09-14	+7(916)233-44-55	d.anisimov3@vkysnoitochka.ru	41000	2023-11-11	1 year	Официант.
63	Ларина	Екатерина	Сергеевна	8	6	1999-01-08	+7(903)344-55-66	e.larina3@vkysnoitochka.ru	40000	2023-06-25	00:00:00	Официант.
64	Ширяев	Герман	Алексеевич	1	7	1981-07-22	+7(916)890-12-34	g.shiryaev9@vkysnoitochka.ru	98000	2021-04-30	8 years	Управляющий.
65	Цветкова	Любовь	Федоровна	2	7	1990-04-05	+7(903)901-23-45	l.tsvetkova9@vkysnoitochka.ru	57000	2022-03-14	6 years	Администратор.
66	Марков	Эдуард	Робертович	4	7	1987-01-11	+7(926)012-34-56	e.markov9@vkysnoitochka.ru	53000	2022-06-25	4 years	Менеджер смены.
67	Куприянова	София	Артемовна	6	7	1994-09-16	+7(905)123-45-67	s.kupriyanova9@vkysnoitochka.ru	49000	2023-02-28	1 year	Повар.
68	Лазарев	Всеволод	Иванович	7	7	1999-12-24	+7(915)234-56-78	v.lazarev9@vkysnoitochka.ru	43000	2023-08-17	00:00:00	Кассир.
69	Исакова	Ярослава	Максимовна	8	7	2002-05-03	+7(903)345-67-89	y.isakova9@vkysnoitochka.ru	36000	2024-02-05	1 year	Официант.
70	Сазонов	Вениамин	Аркадьевич	9	7	1975-10-13	+7(916)456-78-90	v.sazonov9@vkysnoitochka.ru	39000	2022-01-22	1 year	Уборщик.
71	Рябова	Эвелина	Дамировна	5	7	1998-06-28	+7(925)567-89-01	e.ryabova9@vkysnoitochka.ru	40000	2023-05-10	2 years	Бариста.
72	Панфилов	Руслан	Маратович	1	8	1984-12-01	+7(916)789-01-23	r.panfilov8@vkysnoitochka.ru	95000	2022-05-10	12 years	Управляющий небольшой точки.
73	Родионова	Вероника	Сергеевна	2	8	1996-02-26	+7(903)890-12-34	v.rodionova8@vkysnoitochka.ru	55000	2023-01-18	6 years	Администратор (совмещает кассира).
74	Лаптев	Юрий	Геннадьевич	4	8	1991-05-17	+7(926)901-23-45	y.laptev8@vkysnoitochka.ru	52000	2022-09-03	7 years	Менеджер смены.
75	Сорокина	Инна	Валерьевна	6	8	1989-08-09	+7(905)012-34-56	i.sorokina8@vkysnoitochka.ru	48000	2022-07-12	8 years	Повар (единственный).
76	Гребнев	Арсений	Павлович	7	8	1998-10-31	+7(915)123-45-67	a.grebnev8@vkysnoitochka.ru	44000	2023-04-05	1 year	Кассир.
77	Михеева	Кристина	Андреевна	8	8	2000-03-14	+7(903)234-56-78	k.mikheeva8@vkysnoitochka.ru	37000	2023-12-01	00:00:00	Официант.
78	Золотарев	Степан	Эдуардович	9	8	1970-06-20	+7(916)345-67-89	s.zolotarev8@vkysnoitochka.ru	37500	2021-11-11	3 years	Уборщик.
79	Казакова	Амалия	Ринатовна	5	8	1997-11-08	+7(925)456-78-90	a.kazakova8@vkysnoitochka.ru	41000	2023-07-20	6 years	Бариста (совмещает официанта).
80	Филиппов	Глеб	Артурович	1	9	1987-05-06	+7(916)567-89-01	g.filippov6@vkysnoitochka.ru	100000	2022-01-20	7 years	Молодой управляющий.
81	Мельникова	Эльвира	Рашидовна	2	9	1993-08-15	+7(903)678-90-12	e.melnikova6@vkysnoitochka.ru	58000	2022-06-11	5 years	Администратор.
82	Шестаков	Игнат	Валерьевич	4	9	1989-10-09	+7(926)789-01-23	i.shestakov6@vkysnoitochka.ru	54000	2022-04-05	8 years	Менеджер смены.
83	Горбунова	Василиса	Михайловна	6	9	1990-03-27	+7(905)890-12-34	v.gorbunova6@vkysnoitochka.ru	50000	2022-11-30	7 years	Старший повар.
84	Маркин	Данила	Александрович	7	9	1996-01-12	+7(915)901-23-45	d.markin6@vkysnoitochka.ru	47000	2023-05-22	2 years	Кассир.
85	Зимина	Арина	Евгеньевна	8	9	1999-07-04	+7(903)012-34-56	a.zimina6@vkysnoitochka.ru	40000	2023-10-15	00:00:00	Официант.
86	Лукин	Матвей	Арсентьевич	9	9	1973-12-23	+7(916)121-23-34	m.lukin6@vkysnoitochka.ru	38500	2021-08-14	1 year	Уборщик.
87	Белозерова	Маргарита	Анатольевна	5	9	1998-04-18	+7(925)232-34-45	m.belozerova6@vkysnoitochka.ru	42000	2023-08-01	1 year	Бариста.
88	Котов	Святослав	Игоревич	6	9	1994-06-29	+7(905)343-45-56	s.kotov6@vkysnoitochka.ru	49000	2023-01-12	4 years	Повар.
89	Селезнева	Полина	Викторовна	8	9	2000-09-10	+7(915)454-56-67	p.selezneva6@vkysnoitochka.ru	39000	2024-01-25	00:00:00	Официант.
90	Кондратьев	Валерий	Львович	1	10	1979-02-14	+7(916)678-90-12	v.kondratiev7@vkysnoitochka.ru	107000	2019-11-08	7 years	Опытный управляющий.
91	Лыкова	Анжела	Камильевна	2	10	1988-07-03	+7(903)789-01-23	a.lykova7@vkysnoitochka.ru	62000	2020-05-22	10 years	Администратор.
92	Савин	Олег	Аркадьевич	4	10	1992-11-19	+7(926)890-12-34	o.savin7@vkysnoitochka.ru	57000	2021-07-07	5 years	Менеджер смены.
93	Громова	Стелла	Романовна	6	10	1996-09-05	+7(905)901-23-45	s.gromova7@vkysnoitochka.ru	47000	2022-12-18	2 years	Повар.
94	Куликов	Виталий	Денисович	7	10	1997-04-28	+7(915)012-34-56	v.kulikov7@vkysnoitochka.ru	46000	2023-03-30	1 year	Кассир.
95	Еремеева	Лилия	Тимуровна	8	10	2001-01-15	+7(903)123-45-67	l.eremeeva7@vkysnoitochka.ru	38000	2023-09-12	12 years	Официант.
96	Широков	Федор	Степанович	9	10	1968-08-10	+7(916)234-56-78	f.shirokov7@vkysnoitochka.ru	40000	2020-02-28	7 years	Уборщик.
97	Афанасьева	Ксения	Глебовна	5	10	1999-12-07	+7(925)345-67-89	k.afanasyeva7@vkysnoitochka.ru	41000	2023-11-05	3 years	Бариста.
98	Майоров	Семен	Владиславович	6	10	1983-03-24	+7(905)456-78-90	s.mayorov7@vkysnoitochka.ru	53000	2021-10-31	8 years	Повар-универсал.
99	Нестерова	Алеся	Яновна	7	10	1995-06-12	+7(915)567-89-01	a.nesterova7@vkysnoitochka.ru	49000	2022-08-07	3 years	Кассир.
\.


--
-- TOC entry 5077 (class 0 OID 18141)
-- Dependencies: 220
-- Data for Name: establishment; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.establishment (establishment_id, name, address, postal_code, phone, email, employee_count, city_id) FROM stdin;
1	Вкусно и точка - Мясницкая	Мясницкая ул., 14/2, стр. 1	101000	+74956212329	myasnitskaya@vkusno.ru	12	1
2	Вкусно и точка - Невский Центр	Невский пр., д. 114-116	191025	+78124493378	nevsky@vkusno.ru	12	2
3	Вкусно и точка - Красноармейская	1-я Красноармейская ул., д. 15	190005	+78124947226	krasnoarmeyskaya@vkusno.ru	10	2
4	Вкусно и точка - Свободы	ул. Свободы, д. 59	150000	+74852727125	svobody@vkusno.ru	7	3
5	Вкусно и точка - Театральная	ул. Театральная, д. 30	236022	+74012616466	teatralnaya@vkusno.ru	10	4
6	Вкусно и точка - Красная Пресня	ул. Красная Пресня, д. 31	123022	+74957556803	presnya@vkusno.ru	12	1
7	Вкусно и точка - Советский	Советский пр., д. 4В	236022	+74012311037	sovetskiy@vkusno.ru	8	4
8	Вкусно и точка - Фрунзе	пр. Фрунзе, д. 42	150006	+74852637056	frunze@vkusno.ru	8	3
9	Вкусно и точка - Ярцевская	Ярцевская ул., д. 19	121552	+74999290783	yartsevskaya@vkusno.ru	10	1
10	Вкусно и точка - Ефимова	ул. Ефимова, д. 2	190031	+78124493508	yefimova@vkusno.ru	10	2
\.


--
-- TOC entry 5092 (class 0 OID 18234)
-- Dependencies: 235
-- Data for Name: ingredient; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.ingredient (ingredient_id, name, supplier_id, stock_quantity) FROM stdin;
1	Говяжья котлета 100г	1	5000
2	Куриное филе	1	3000
3	Куриные наггетсы замороженные	1	8000
4	Бекон	1	2000
5	Рыбное филе	1	1000
6	Картофель для фри	2	10000
7	Картофель для по-деревенски	2	5000
8	Лук репчатый	2	3000
9	Помидоры	2	2000
10	Огурцы маринованные	2	4000
11	Листья салата	2	1500
12	Луковые кольца замороженные	2	3000
13	Сыр чеддер	3	6000
14	Сыр для палочек	3	2000
15	Молоко	3	200
16	Сливочное масло	3	500
17	Сироп Coca-Cola	4	500
18	Сироп Fanta	4	300
19	Сироп Sprite	4	300
20	Сок апельсиновый	4	200
21	Вода питьевая	4	400
22	Булочки для бургеров	5	8000
23	Тесто для пирожков	5	3000
24	Тесто для пончиков	5	2000
25	Круассаны	5	1000
26	Блины Готов к выдачеые	5	800
27	Сыр для чизбургера	6	7000
28	Сыр плавленый	6	2000
29	Кетчуп	7	1000
30	Майонез	7	1000
31	Соус BBQ	7	800
32	Соус чесночный	7	600
33	Соль	7	5000
34	Перец черный	7	3000
35	Специи для картофеля	7	4000
36	Мороженое ванильное	8	3000
37	Мороженое шоколадное	8	2000
38	Начинка для пирожков (вишня)	8	1500
39	Начинка для пирожков (яблоко)	8	1500
40	Шоколад для глазури	8	800
41	Кофе зерновой	9	200
42	Чай черный	9	150
43	Чай зеленый	9	100
44	Какао-порошок	9	80
45	Сиропы для кофе (ваниль, карамель)	9	120
46	Яйца куриные	1	5000
47	Мука	5	3000
48	Растительное масло	7	1000
49	Сахар	7	2000
\.


--
-- TOC entry 5083 (class 0 OID 18180)
-- Dependencies: 226
-- Data for Name: menu; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.menu (menu_id, establishment_id, name) FROM stdin;
1	1	Основное меню
2	1	Завтраки (до 11:00)
3	1	Комбо-наборы
4	1	Сезонные блюда
5	1	Детское меню
6	1	Десерты и напитки
7	2	Основное меню
8	2	Завтраки (до 11:00)
9	2	Комбо-наборы
10	2	Детское меню
11	2	Кофе и десерты
12	3	Основное меню
13	3	Завтраки (до 11:00)
14	3	Комбо-наборы
15	3	Сезонная новинка
16	4	Основное меню
17	4	Завтраки (до 11:00)
18	4	Популярные комбо
19	5	Основное меню
20	5	Завтраки (до 11:00)
21	5	Комбо-наборы
22	5	Акционные наборы
23	6	Основное меню
24	6	Завтраки (до 11:00)
25	6	Комбо-наборы
26	6	Специальные предложения
27	6	Детское меню
28	6	Десертная карта
29	7	Основное меню
30	7	Завтраки (до 11:00)
31	7	Комбо-наборы
32	8	Основное меню
33	8	Завтраки (до 11:00)
34	9	Основное меню
35	9	Завтраки (до 11:00)
36	9	Комбо-наборы
37	9	Спецпредложение недели
38	10	Основное меню
39	10	Завтраки (до 11:00)
40	10	Комбо-наборы
41	10	Напитки и десерты
\.


--
-- TOC entry 5088 (class 0 OID 18210)
-- Dependencies: 231
-- Data for Name: menu_content; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.menu_content (dish_id, menu_id, is_available) FROM stdin;
1	1	t
2	1	t
3	1	t
4	1	t
5	1	t
6	1	t
7	1	t
8	1	t
9	1	t
10	1	t
11	1	t
12	1	t
13	1	t
14	1	t
15	1	t
16	1	t
17	1	t
18	1	t
19	1	t
20	1	t
21	1	t
22	1	t
23	1	t
24	1	t
25	1	t
26	1	t
27	1	t
28	1	t
29	1	t
30	1	t
31	2	t
32	2	t
33	2	t
34	2	t
35	2	t
36	3	t
37	3	t
38	3	t
39	3	t
40	3	t
51	4	t
52	4	f
53	4	t
54	4	t
41	5	t
42	5	t
43	5	t
44	5	t
45	5	t
25	6	t
26	6	t
27	6	t
28	6	t
29	6	t
30	6	t
46	6	t
47	6	t
48	6	t
49	6	t
50	6	t
55	6	t
56	6	t
57	6	t
58	6	t
1	7	t
2	7	t
3	7	t
4	7	t
5	7	t
6	7	t
7	7	t
8	7	t
9	7	t
10	7	t
11	7	t
12	7	t
13	7	t
14	7	t
15	7	t
16	7	t
17	7	t
18	7	t
19	7	t
20	7	t
21	7	t
22	7	t
23	7	t
24	7	t
25	7	t
26	7	t
27	7	t
28	7	t
29	7	t
30	7	t
31	8	t
32	8	t
33	8	t
34	8	t
35	8	t
36	9	t
37	9	t
38	9	t
39	9	t
40	9	t
51	10	t
54	10	t
61	10	t
62	10	t
41	11	t
42	11	t
43	11	t
44	11	t
45	11	t
46	12	t
47	12	t
48	12	t
49	12	t
50	12	t
25	12	t
26	12	t
27	12	t
28	12	t
29	12	t
30	12	t
1	13	t
2	13	t
3	13	f
4	13	t
5	13	f
6	13	f
7	13	t
8	13	t
9	13	f
10	13	t
11	13	f
12	13	f
13	13	t
14	13	t
15	13	f
16	13	t
17	13	f
18	13	t
19	13	t
20	13	t
21	13	t
22	13	t
23	13	f
24	13	t
25	13	t
26	13	t
27	13	t
28	13	t
29	13	f
30	13	t
31	14	t
32	14	t
33	14	f
34	14	t
35	14	t
36	15	t
37	15	t
38	15	t
39	15	f
40	15	t
61	16	t
62	16	t
1	17	t
2	17	t
3	17	f
4	17	t
5	17	f
6	17	f
7	17	t
8	17	t
9	17	f
10	17	f
11	17	f
12	17	f
13	17	t
14	17	f
15	17	f
16	17	t
17	17	f
18	17	f
19	17	t
20	17	f
21	17	t
22	17	t
23	17	f
24	17	t
25	17	t
26	17	t
27	17	f
28	17	f
29	17	f
30	17	t
31	18	t
32	18	t
33	18	f
34	18	f
35	18	f
36	19	t
37	19	t
38	19	f
39	19	f
40	19	f
1	20	t
2	20	t
3	20	t
4	20	t
5	20	f
6	20	t
7	20	t
8	20	t
9	20	t
10	20	t
11	20	f
12	20	f
13	20	t
14	20	t
15	20	f
16	20	t
17	20	t
18	20	t
19	20	t
20	20	t
21	20	t
22	20	t
23	20	t
24	20	t
25	20	t
26	20	t
27	20	t
28	20	t
29	20	t
30	20	t
31	21	t
32	21	t
33	21	t
34	21	t
35	21	t
36	22	t
37	22	t
38	22	t
39	22	t
40	22	t
70	23	t
71	23	t
72	23	f
73	23	t
1	24	t
2	24	t
3	24	t
4	24	t
5	24	t
6	24	t
7	24	t
8	24	t
9	24	t
10	24	t
11	24	t
12	24	t
13	24	t
14	24	t
15	24	t
16	24	t
17	24	t
18	24	t
19	24	t
20	24	t
21	24	t
22	24	t
23	24	t
24	24	t
25	24	t
26	24	t
27	24	t
28	24	t
29	24	t
30	24	t
31	25	t
32	25	t
33	25	t
34	25	t
35	25	t
36	26	t
37	26	t
38	26	t
39	26	t
40	26	t
63	27	t
64	27	t
65	27	t
66	27	t
41	28	t
42	28	t
43	28	t
44	28	t
45	28	t
25	29	t
26	29	t
27	29	t
28	29	t
29	29	t
30	29	t
46	29	t
47	29	t
48	29	t
49	29	t
50	29	t
1	30	t
2	30	t
3	30	f
4	30	t
5	30	f
6	30	f
7	30	t
8	30	t
9	30	f
10	30	t
11	30	f
12	30	f
13	30	t
14	30	t
15	30	f
16	30	t
17	30	f
18	30	t
19	30	t
20	30	t
21	30	t
22	30	t
23	30	f
24	30	t
25	30	t
26	30	t
27	30	t
28	30	f
29	30	t
30	30	t
31	31	t
32	31	t
33	31	f
34	31	t
35	31	t
36	32	t
37	32	t
38	32	t
39	32	f
40	32	t
1	33	t
2	33	t
3	33	f
4	33	t
5	33	f
6	33	f
7	33	t
8	33	t
9	33	f
10	33	f
11	33	f
12	33	f
13	33	t
14	33	f
15	33	f
16	33	t
17	33	f
18	33	f
19	33	t
20	33	f
21	33	t
22	33	f
23	33	f
24	33	t
25	33	t
26	33	f
27	33	f
28	33	f
29	33	f
30	33	t
31	34	t
32	34	f
33	34	f
34	34	f
35	34	f
1	35	t
2	35	t
3	35	t
4	35	t
5	35	f
6	35	t
7	35	t
8	35	t
9	35	t
10	35	t
11	35	f
12	35	f
13	35	t
14	35	t
15	35	f
16	35	t
17	35	t
18	35	t
19	35	t
20	35	t
21	35	t
22	35	t
23	35	t
24	35	t
25	35	t
26	35	t
27	35	t
28	35	t
29	35	t
30	35	t
31	36	t
32	36	t
33	36	t
34	36	t
35	36	t
36	37	t
37	37	t
38	37	t
39	37	t
40	37	t
67	38	t
68	38	t
69	38	f
1	39	t
2	39	t
3	39	t
4	39	t
5	39	f
6	39	f
7	39	t
8	39	t
9	39	t
10	39	t
11	39	f
12	39	f
13	39	t
14	39	t
15	39	f
16	39	t
17	39	t
18	39	t
19	39	t
20	39	t
21	39	t
22	39	t
23	39	t
24	39	t
25	39	t
26	39	t
27	39	t
28	39	t
29	39	t
30	39	t
31	40	t
32	40	t
33	40	f
34	40	t
35	40	t
36	41	t
37	41	t
38	41	t
39	41	t
40	41	t
\.


--
-- TOC entry 5096 (class 0 OID 18256)
-- Dependencies: 239
-- Data for Name: order_personal; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.order_personal (order_id, establishment_id, dish_id, quantity, order_datetime, status, custom_note) FROM stdin;
1	1	1	2	2024-01-15 12:30:00	Готов к выдаче	Без сыра
2	1	7	1	2024-01-15 12:30:00	Готов к выдаче	\N
3	1	19	2	2024-01-15 12:30:00	Готов к выдаче	\N
4	1	2	1	2024-01-15 13:45:00	Завершен	Без лука
5	1	8	1	2024-01-15 13:45:00	Завершен	\N
6	1	27	3	2024-01-15 14:20:00	Готов к выдаче	Добавить сыр
7	1	36	1	2024-01-15 18:00:00	Готовится	\N
8	2	3	1	2024-01-15 11:15:00	Готов к выдаче	\N
9	2	13	2	2024-01-15 11:15:00	Готов к выдаче	Добавить бекон
10	2	21	1	2024-01-15 11:15:00	Готов к выдаче	\N
11	2	31	1	2024-01-15 09:30:00	Завершен	\N
12	2	46	1	2024-01-15 13:00:00	Готов к выдаче	\N
13	2	55	1	2024-01-15 13:00:00	Готов к выдаче	\N
14	3	4	2	2024-01-15 19:30:00	Готовится	\N
15	3	10	1	2024-01-15 19:30:00	Готовится	\N
16	3	25	2	2024-01-15 19:30:00	Готовится	\N
17	3	6	1	2024-01-15 20:15:00	Принят	\N
18	4	1	1	2024-01-15 12:00:00	Готов к выдаче	\N
19	4	7	1	2024-01-15 12:00:00	Готов к выдаче	Без соли
20	4	19	1	2024-01-15 12:00:00	Готов к выдаче	\N
21	4	41	2	2024-01-15 17:30:00	Готов к выдаче	Добавить котлету
22	5	2	2	2024-01-15 14:45:00	Завершен	Добавить перец халапеньо
23	5	9	1	2024-01-15 14:45:00	Завершен	\N
24	5	26	1	2024-01-15 14:45:00	Завершен	\N
25	5	38	1	2024-01-15 16:20:00	Готов к выдаче	Добавить сыр
26	6	5	1	2024-01-15 13:30:00	Готов к выдаче	\N
27	6	11	1	2024-01-15 13:30:00	Готов к выдаче	\N
28	6	23	1	2024-01-15 13:30:00	Готов к выдаче	\N
29	6	47	2	2024-01-15 21:00:00	Готовится	\N
30	7	3	1	2024-01-15 15:10:00	Готов к выдаче	Добавить сыр
31	7	10	1	2024-01-15 15:10:00	Готов к выдаче	Без соли и перца
32	7	22	1	2024-01-15 15:10:00	Готов к выдаче	\N
33	8	4	1	2024-01-15 18:45:00	Принят	\N
34	8	14	1	2024-01-15 18:45:00	Принят	\N
35	8	20	1	2024-01-15 18:45:00	Принят	\N
36	9	1	1	2024-01-15 11:20:00	Завершен	\N
37	9	31	1	2024-01-15 11:20:00	Завершен	\N
38	9	56	1	2024-01-15 11:20:00	Завершен	Без лука
39	9	36	2	2024-01-15 19:30:00	Готов к выдаче	Без соуса
40	10	2	3	2024-01-15 12:45:00	Готов к выдаче	Добавить перец халапеньо
41	10	8	2	2024-01-15 12:45:00	Готов к выдаче	\N
42	10	19	3	2024-01-15 12:45:00	Готов к выдаче	\N
43	10	6	1	2024-01-15 14:00:00	Готов к выдаче	\N
\.


--
-- TOC entry 5098 (class 0 OID 18277)
-- Dependencies: 241
-- Data for Name: order_special_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.order_special_requests (order_special_id, order_id, dish_id, request_id) FROM stdin;
1	2	2	4
2	8	7	3
3	17	3	8
4	21	2	1
5	22	38	7
6	26	5	2
7	32	2	5
8	32	2	6
9	33	6	1
10	40	6	6
\.


--
-- TOC entry 5079 (class 0 OID 18154)
-- Dependencies: 222
-- Data for Name: position; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public."position" (position_id, name) FROM stdin;
1	Управляющий рестораном
2	Администратор
3	Менеджер по подбору персонала
4	Менеджер смены
5	Бариста
6	Повар
7	Кассир
8	Официант
9	Уборщик
\.


--
-- TOC entry 5094 (class 0 OID 18247)
-- Dependencies: 237
-- Data for Name: special_requests; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.special_requests (request_id, name) FROM stdin;
1	Без сыра
2	Без соуса
3	Без соли и перца
4	Без лука
5	Добавить перец халапеньо
6	Добавить сыр
7	Добавить бекон
8	Добавить котлету
\.


--
-- TOC entry 5090 (class 0 OID 18227)
-- Dependencies: 233
-- Data for Name: supplier; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.supplier (supplier_id, company_name, phone, email) FROM stdin;
1	Мясной Двор	+7(495)111-22-33	info@myasnoy-dvor.ru
2	Овощной Радуга	+7(495)222-33-44	sales@ovosh-rada.ru
3	Молочные Продукты	+7(495)333-44-55	milk@moloko-prod.ru
4	Напитки и Сиропы	+7(495)444-55-66	order@drinks-syrup.ru
5	Хлеб и Выпечка	+7(495)555-66-77	bakery@hleb-prod.ru
6	Сырный Мир	+7(495)666-77-88	cheese@cheese-world.ru
7	Соусы и Приправы	+7(495)777-88-99	sauce@sous-priprav.ru
8	Мороженое и Десерты	+7(495)888-99-00	icecream@desert-prod.ru
9	Кофе и Чай	+7(495)999-00-11	coffee@tea-coffee.ru
10	Упаковка и Бумага	+7(495)000-11-22	pack@upakovka.ru
\.


--
-- TOC entry 5159 (class 0 OID 0)
-- Dependencies: 227
-- Name: category_of_dishes_category_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.category_of_dishes_category_id_seq', 14, true);


--
-- TOC entry 5160 (class 0 OID 0)
-- Dependencies: 217
-- Name: city_city_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.city_city_id_seq', 4, true);


--
-- TOC entry 5161 (class 0 OID 0)
-- Dependencies: 229
-- Name: dish_dish_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.dish_dish_id_seq', 74, true);


--
-- TOC entry 5162 (class 0 OID 0)
-- Dependencies: 223
-- Name: employee_employee_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.employee_employee_id_seq', 99, true);


--
-- TOC entry 5163 (class 0 OID 0)
-- Dependencies: 219
-- Name: establishment_establishment_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.establishment_establishment_id_seq', 10, true);


--
-- TOC entry 5164 (class 0 OID 0)
-- Dependencies: 234
-- Name: ingredient_ingredient_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.ingredient_ingredient_id_seq', 49, true);


--
-- TOC entry 5165 (class 0 OID 0)
-- Dependencies: 225
-- Name: menu_menu_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.menu_menu_id_seq', 41, true);


--
-- TOC entry 5166 (class 0 OID 0)
-- Dependencies: 238
-- Name: order_personal_order_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.order_personal_order_id_seq', 43, true);


--
-- TOC entry 5167 (class 0 OID 0)
-- Dependencies: 240
-- Name: order_special_requests_order_special_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.order_special_requests_order_special_id_seq', 10, true);


--
-- TOC entry 5168 (class 0 OID 0)
-- Dependencies: 221
-- Name: position_position_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.position_position_id_seq', 9, true);


--
-- TOC entry 5169 (class 0 OID 0)
-- Dependencies: 236
-- Name: special_requests_request_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.special_requests_request_id_seq', 8, true);


--
-- TOC entry 5170 (class 0 OID 0)
-- Dependencies: 232
-- Name: supplier_supplier_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.supplier_supplier_id_seq', 10, true);


--
-- TOC entry 4897 (class 2606 OID 18353)
-- Name: app_user_establishment app_user_establishment_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.app_user_establishment
    ADD CONSTRAINT app_user_establishment_pkey PRIMARY KEY (db_role_name);


--
-- TOC entry 4875 (class 2606 OID 18197)
-- Name: category_of_dishes category_of_dishes_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.category_of_dishes
    ADD CONSTRAINT category_of_dishes_pkey PRIMARY KEY (category_id);


--
-- TOC entry 4865 (class 2606 OID 18139)
-- Name: city city_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.city
    ADD CONSTRAINT city_pkey PRIMARY KEY (city_id);


--
-- TOC entry 4895 (class 2606 OID 18306)
-- Name: dish_ingredients dish_ingredients_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish_ingredients
    ADD CONSTRAINT dish_ingredients_pkey PRIMARY KEY (dish_id, ingredient_id);


--
-- TOC entry 4877 (class 2606 OID 18204)
-- Name: dish dish_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish
    ADD CONSTRAINT dish_pkey PRIMARY KEY (dish_id);


--
-- TOC entry 4871 (class 2606 OID 18168)
-- Name: employee employee_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.employee
    ADD CONSTRAINT employee_pkey PRIMARY KEY (employee_id);


--
-- TOC entry 4867 (class 2606 OID 18147)
-- Name: establishment establishment_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.establishment
    ADD CONSTRAINT establishment_pkey PRIMARY KEY (establishment_id);


--
-- TOC entry 4883 (class 2606 OID 18240)
-- Name: ingredient ingredient_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ingredient
    ADD CONSTRAINT ingredient_pkey PRIMARY KEY (ingredient_id);


--
-- TOC entry 4879 (class 2606 OID 18215)
-- Name: menu_content menu_content_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_content
    ADD CONSTRAINT menu_content_pkey PRIMARY KEY (dish_id, menu_id);


--
-- TOC entry 4873 (class 2606 OID 18185)
-- Name: menu menu_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu
    ADD CONSTRAINT menu_pkey PRIMARY KEY (menu_id);


--
-- TOC entry 4889 (class 2606 OID 18265)
-- Name: order_personal order_personal_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_personal
    ADD CONSTRAINT order_personal_pkey PRIMARY KEY (order_id);


--
-- TOC entry 4891 (class 2606 OID 18284)
-- Name: order_special_requests order_special_requests_order_id_dish_id_request_id_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests
    ADD CONSTRAINT order_special_requests_order_id_dish_id_request_id_key UNIQUE (order_id, dish_id, request_id);


--
-- TOC entry 4893 (class 2606 OID 18282)
-- Name: order_special_requests order_special_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests
    ADD CONSTRAINT order_special_requests_pkey PRIMARY KEY (order_special_id);


--
-- TOC entry 4869 (class 2606 OID 18159)
-- Name: position position_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public."position"
    ADD CONSTRAINT position_pkey PRIMARY KEY (position_id);


--
-- TOC entry 4885 (class 2606 OID 18254)
-- Name: special_requests special_requests_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.special_requests
    ADD CONSTRAINT special_requests_name_key UNIQUE (name);


--
-- TOC entry 4887 (class 2606 OID 18252)
-- Name: special_requests special_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.special_requests
    ADD CONSTRAINT special_requests_pkey PRIMARY KEY (request_id);


--
-- TOC entry 4881 (class 2606 OID 18232)
-- Name: supplier supplier_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.supplier
    ADD CONSTRAINT supplier_pkey PRIMARY KEY (supplier_id);


--
-- TOC entry 4914 (class 2620 OID 18366)
-- Name: employee t_employee_count_sync_del; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER t_employee_count_sync_del AFTER DELETE ON public.employee FOR EACH ROW EXECUTE FUNCTION public.trg_employee_count_sync();


--
-- TOC entry 4915 (class 2620 OID 18365)
-- Name: employee t_employee_count_sync_ins; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER t_employee_count_sync_ins AFTER INSERT ON public.employee FOR EACH ROW EXECUTE FUNCTION public.trg_employee_count_sync();


--
-- TOC entry 4916 (class 2620 OID 18367)
-- Name: employee t_employee_count_sync_upd; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER t_employee_count_sync_upd AFTER UPDATE OF establishment_id ON public.employee FOR EACH ROW EXECUTE FUNCTION public.trg_employee_count_sync();


--
-- TOC entry 4917 (class 2620 OID 18369)
-- Name: order_personal t_writeoff_ingredients_on_order_complete; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER t_writeoff_ingredients_on_order_complete AFTER UPDATE OF status ON public.order_personal FOR EACH ROW EXECUTE FUNCTION public.trg_writeoff_ingredients_on_order_complete();


--
-- TOC entry 4913 (class 2606 OID 18354)
-- Name: app_user_establishment app_user_establishment_establishment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.app_user_establishment
    ADD CONSTRAINT app_user_establishment_establishment_id_fkey FOREIGN KEY (establishment_id) REFERENCES public.establishment(establishment_id);


--
-- TOC entry 4902 (class 2606 OID 18205)
-- Name: dish dish_category_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish
    ADD CONSTRAINT dish_category_id_fkey FOREIGN KEY (category_id) REFERENCES public.category_of_dishes(category_id);


--
-- TOC entry 4911 (class 2606 OID 18307)
-- Name: dish_ingredients dish_ingredients_dish_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish_ingredients
    ADD CONSTRAINT dish_ingredients_dish_id_fkey FOREIGN KEY (dish_id) REFERENCES public.dish(dish_id);


--
-- TOC entry 4912 (class 2606 OID 18312)
-- Name: dish_ingredients dish_ingredients_ingredient_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.dish_ingredients
    ADD CONSTRAINT dish_ingredients_ingredient_id_fkey FOREIGN KEY (ingredient_id) REFERENCES public.ingredient(ingredient_id);


--
-- TOC entry 4899 (class 2606 OID 18174)
-- Name: employee employee_establishment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.employee
    ADD CONSTRAINT employee_establishment_id_fkey FOREIGN KEY (establishment_id) REFERENCES public.establishment(establishment_id);


--
-- TOC entry 4900 (class 2606 OID 18169)
-- Name: employee employee_position_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.employee
    ADD CONSTRAINT employee_position_id_fkey FOREIGN KEY (position_id) REFERENCES public."position"(position_id);


--
-- TOC entry 4898 (class 2606 OID 18148)
-- Name: establishment establishment_city_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.establishment
    ADD CONSTRAINT establishment_city_id_fkey FOREIGN KEY (city_id) REFERENCES public.city(city_id);


--
-- TOC entry 4905 (class 2606 OID 18241)
-- Name: ingredient ingredient_supplier_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ingredient
    ADD CONSTRAINT ingredient_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES public.supplier(supplier_id);


--
-- TOC entry 4903 (class 2606 OID 18216)
-- Name: menu_content menu_content_dish_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_content
    ADD CONSTRAINT menu_content_dish_id_fkey FOREIGN KEY (dish_id) REFERENCES public.dish(dish_id);


--
-- TOC entry 4904 (class 2606 OID 18221)
-- Name: menu_content menu_content_menu_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu_content
    ADD CONSTRAINT menu_content_menu_id_fkey FOREIGN KEY (menu_id) REFERENCES public.menu(menu_id);


--
-- TOC entry 4901 (class 2606 OID 18186)
-- Name: menu menu_establishment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.menu
    ADD CONSTRAINT menu_establishment_id_fkey FOREIGN KEY (establishment_id) REFERENCES public.establishment(establishment_id);


--
-- TOC entry 4906 (class 2606 OID 18271)
-- Name: order_personal order_personal_dish_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_personal
    ADD CONSTRAINT order_personal_dish_id_fkey FOREIGN KEY (dish_id) REFERENCES public.dish(dish_id);


--
-- TOC entry 4907 (class 2606 OID 18266)
-- Name: order_personal order_personal_establishment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_personal
    ADD CONSTRAINT order_personal_establishment_id_fkey FOREIGN KEY (establishment_id) REFERENCES public.establishment(establishment_id);


--
-- TOC entry 4908 (class 2606 OID 18290)
-- Name: order_special_requests order_special_requests_dish_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests
    ADD CONSTRAINT order_special_requests_dish_id_fkey FOREIGN KEY (dish_id) REFERENCES public.dish(dish_id);


--
-- TOC entry 4909 (class 2606 OID 18285)
-- Name: order_special_requests order_special_requests_order_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests
    ADD CONSTRAINT order_special_requests_order_id_fkey FOREIGN KEY (order_id) REFERENCES public.order_personal(order_id) ON DELETE CASCADE;


--
-- TOC entry 4910 (class 2606 OID 18295)
-- Name: order_special_requests order_special_requests_request_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.order_special_requests
    ADD CONSTRAINT order_special_requests_request_id_fkey FOREIGN KEY (request_id) REFERENCES public.special_requests(request_id);


--
-- TOC entry 5069 (class 0 OID 18256)
-- Dependencies: 239
-- Name: order_personal; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.order_personal ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 5072 (class 3256 OID 18362)
-- Name: order_personal p_order_personal_cooks_select; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY p_order_personal_cooks_select ON public.order_personal FOR SELECT TO cooks USING ((establishment_id = public.current_establishment_id()));


--
-- TOC entry 5073 (class 3256 OID 18363)
-- Name: order_personal p_order_personal_cooks_update; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY p_order_personal_cooks_update ON public.order_personal FOR UPDATE TO cooks USING ((establishment_id = public.current_establishment_id())) WITH CHECK ((establishment_id = public.current_establishment_id()));


--
-- TOC entry 5070 (class 3256 OID 18360)
-- Name: order_personal p_order_personal_managers; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY p_order_personal_managers ON public.order_personal TO managers USING ((establishment_id = public.current_establishment_id())) WITH CHECK ((establishment_id = public.current_establishment_id()));


--
-- TOC entry 5071 (class 3256 OID 18361)
-- Name: order_personal p_order_personal_waiters; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY p_order_personal_waiters ON public.order_personal TO waiters USING ((establishment_id = public.current_establishment_id())) WITH CHECK ((establishment_id = public.current_establishment_id()));


--
-- TOC entry 5106 (class 0 OID 0)
-- Dependencies: 5
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT ALL ON SCHEMA public TO administrators;


--
-- TOC entry 5107 (class 0 OID 0)
-- Dependencies: 266
-- Name: PROCEDURE create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text) FROM PUBLIC;
GRANT ALL ON PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text) TO administrators;
GRANT ALL ON PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text) TO waiters;
GRANT ALL ON PROCEDURE public.create_order(IN p_dish_id integer, IN p_quantity integer, IN p_custom_note text) TO managers;


--
-- TOC entry 5108 (class 0 OID 0)
-- Dependencies: 251
-- Name: FUNCTION current_establishment_id(); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.current_establishment_id() FROM PUBLIC;
GRANT ALL ON FUNCTION public.current_establishment_id() TO administrators;
GRANT ALL ON FUNCTION public.current_establishment_id() TO managers;
GRANT ALL ON FUNCTION public.current_establishment_id() TO cooks;
GRANT ALL ON FUNCTION public.current_establishment_id() TO waiters;


--
-- TOC entry 5109 (class 0 OID 0)
-- Dependencies: 250
-- Name: FUNCTION get_manager_establishment(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.get_manager_establishment() TO administrators;


--
-- TOC entry 5110 (class 0 OID 0)
-- Dependencies: 254
-- Name: FUNCTION is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer); Type: ACL; Schema: public; Owner: postgres
--

REVOKE ALL ON FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) TO administrators;
GRANT ALL ON FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) TO managers;
GRANT ALL ON FUNCTION public.is_dish_available_for_establishment(p_establishment_id integer, p_dish_id integer) TO waiters;


--
-- TOC entry 5111 (class 0 OID 0)
-- Dependencies: 252
-- Name: FUNCTION trg_employee_count_sync(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.trg_employee_count_sync() TO administrators;


--
-- TOC entry 5112 (class 0 OID 0)
-- Dependencies: 253
-- Name: FUNCTION trg_writeoff_ingredients_on_order_complete(); Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON FUNCTION public.trg_writeoff_ingredients_on_order_complete() TO administrators;


--
-- TOC entry 5113 (class 0 OID 0)
-- Dependencies: 249
-- Name: TABLE app_user_establishment; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.app_user_establishment TO administrators;
GRANT SELECT ON TABLE public.app_user_establishment TO analysts;


--
-- TOC entry 5114 (class 0 OID 0)
-- Dependencies: 228
-- Name: TABLE category_of_dishes; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.category_of_dishes TO administrators;
GRANT SELECT ON TABLE public.category_of_dishes TO analysts;
GRANT SELECT ON TABLE public.category_of_dishes TO managers;


--
-- TOC entry 5116 (class 0 OID 0)
-- Dependencies: 227
-- Name: SEQUENCE category_of_dishes_category_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.category_of_dishes_category_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.category_of_dishes_category_id_seq TO analysts;


--
-- TOC entry 5117 (class 0 OID 0)
-- Dependencies: 218
-- Name: TABLE city; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.city TO administrators;
GRANT SELECT ON TABLE public.city TO analysts;


--
-- TOC entry 5119 (class 0 OID 0)
-- Dependencies: 217
-- Name: SEQUENCE city_city_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.city_city_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.city_city_id_seq TO analysts;


--
-- TOC entry 5120 (class 0 OID 0)
-- Dependencies: 235
-- Name: TABLE ingredient; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.ingredient TO administrators;
GRANT SELECT ON TABLE public.ingredient TO analysts;
GRANT SELECT ON TABLE public.ingredient TO managers;


--
-- TOC entry 5121 (class 0 OID 0)
-- Dependencies: 233
-- Name: TABLE supplier; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.supplier TO administrators;
GRANT SELECT ON TABLE public.supplier TO analysts;


--
-- TOC entry 5122 (class 0 OID 0)
-- Dependencies: 246
-- Name: TABLE cook_ingredients_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.cook_ingredients_view TO administrators;
GRANT SELECT ON TABLE public.cook_ingredients_view TO analysts;
GRANT SELECT ON TABLE public.cook_ingredients_view TO cooks;


--
-- TOC entry 5123 (class 0 OID 0)
-- Dependencies: 230
-- Name: TABLE dish; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.dish TO administrators;
GRANT SELECT ON TABLE public.dish TO analysts;
GRANT SELECT ON TABLE public.dish TO managers;


--
-- TOC entry 5124 (class 0 OID 0)
-- Dependencies: 220
-- Name: TABLE establishment; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.establishment TO administrators;
GRANT SELECT ON TABLE public.establishment TO analysts;


--
-- TOC entry 5125 (class 0 OID 0)
-- Dependencies: 239
-- Name: TABLE order_personal; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.order_personal TO administrators;
GRANT INSERT ON TABLE public.order_personal TO waiters;


--
-- TOC entry 5126 (class 0 OID 0)
-- Dependencies: 239 5125
-- Name: COLUMN order_personal.status; Type: ACL; Schema: public; Owner: postgres
--

GRANT UPDATE(status) ON TABLE public.order_personal TO managers;
GRANT UPDATE(status) ON TABLE public.order_personal TO cooks;
GRANT UPDATE(status) ON TABLE public.order_personal TO waiters;


--
-- TOC entry 5127 (class 0 OID 0)
-- Dependencies: 245
-- Name: TABLE cook_orders_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.cook_orders_view TO administrators;
GRANT SELECT ON TABLE public.cook_orders_view TO analysts;
GRANT SELECT ON TABLE public.cook_orders_view TO cooks;


--
-- TOC entry 5129 (class 0 OID 0)
-- Dependencies: 229
-- Name: SEQUENCE dish_dish_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.dish_dish_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.dish_dish_id_seq TO analysts;


--
-- TOC entry 5130 (class 0 OID 0)
-- Dependencies: 242
-- Name: TABLE dish_ingredients; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.dish_ingredients TO administrators;
GRANT SELECT ON TABLE public.dish_ingredients TO analysts;
GRANT SELECT ON TABLE public.dish_ingredients TO managers;
GRANT SELECT ON TABLE public.dish_ingredients TO cooks;


--
-- TOC entry 5131 (class 0 OID 0)
-- Dependencies: 224
-- Name: TABLE employee; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.employee TO administrators;
GRANT SELECT ON TABLE public.employee TO analysts;


--
-- TOC entry 5133 (class 0 OID 0)
-- Dependencies: 223
-- Name: SEQUENCE employee_employee_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.employee_employee_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.employee_employee_id_seq TO analysts;


--
-- TOC entry 5135 (class 0 OID 0)
-- Dependencies: 219
-- Name: SEQUENCE establishment_establishment_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.establishment_establishment_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.establishment_establishment_id_seq TO analysts;


--
-- TOC entry 5137 (class 0 OID 0)
-- Dependencies: 234
-- Name: SEQUENCE ingredient_ingredient_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.ingredient_ingredient_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.ingredient_ingredient_id_seq TO analysts;


--
-- TOC entry 5138 (class 0 OID 0)
-- Dependencies: 244
-- Name: TABLE manager_establishment_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.manager_establishment_view TO administrators;
GRANT SELECT ON TABLE public.manager_establishment_view TO analysts;
GRANT SELECT ON TABLE public.manager_establishment_view TO managers;


--
-- TOC entry 5139 (class 0 OID 0)
-- Dependencies: 243
-- Name: TABLE manager_orders_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.manager_orders_view TO administrators;
GRANT SELECT ON TABLE public.manager_orders_view TO analysts;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.manager_orders_view TO managers;


--
-- TOC entry 5140 (class 0 OID 0)
-- Dependencies: 226
-- Name: TABLE menu; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.menu TO administrators;
GRANT SELECT ON TABLE public.menu TO analysts;
GRANT SELECT ON TABLE public.menu TO managers;


--
-- TOC entry 5141 (class 0 OID 0)
-- Dependencies: 231
-- Name: TABLE menu_content; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.menu_content TO administrators;
GRANT SELECT ON TABLE public.menu_content TO analysts;
GRANT SELECT ON TABLE public.menu_content TO managers;


--
-- TOC entry 5143 (class 0 OID 0)
-- Dependencies: 225
-- Name: SEQUENCE menu_menu_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.menu_menu_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.menu_menu_id_seq TO analysts;


--
-- TOC entry 5145 (class 0 OID 0)
-- Dependencies: 238
-- Name: SEQUENCE order_personal_order_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.order_personal_order_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.order_personal_order_id_seq TO analysts;


--
-- TOC entry 5146 (class 0 OID 0)
-- Dependencies: 241
-- Name: TABLE order_special_requests; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.order_special_requests TO administrators;
GRANT SELECT ON TABLE public.order_special_requests TO analysts;
GRANT INSERT ON TABLE public.order_special_requests TO waiters;


--
-- TOC entry 5148 (class 0 OID 0)
-- Dependencies: 240
-- Name: SEQUENCE order_special_requests_order_special_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.order_special_requests_order_special_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.order_special_requests_order_special_id_seq TO analysts;


--
-- TOC entry 5149 (class 0 OID 0)
-- Dependencies: 222
-- Name: TABLE "position"; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public."position" TO administrators;
GRANT SELECT ON TABLE public."position" TO analysts;


--
-- TOC entry 5151 (class 0 OID 0)
-- Dependencies: 221
-- Name: SEQUENCE position_position_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.position_position_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.position_position_id_seq TO analysts;


--
-- TOC entry 5152 (class 0 OID 0)
-- Dependencies: 237
-- Name: TABLE special_requests; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.special_requests TO administrators;
GRANT SELECT ON TABLE public.special_requests TO analysts;
GRANT SELECT ON TABLE public.special_requests TO waiters;


--
-- TOC entry 5154 (class 0 OID 0)
-- Dependencies: 236
-- Name: SEQUENCE special_requests_request_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.special_requests_request_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.special_requests_request_id_seq TO analysts;


--
-- TOC entry 5156 (class 0 OID 0)
-- Dependencies: 232
-- Name: SEQUENCE supplier_supplier_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.supplier_supplier_id_seq TO administrators;
GRANT USAGE ON SEQUENCE public.supplier_supplier_id_seq TO analysts;


--
-- TOC entry 5157 (class 0 OID 0)
-- Dependencies: 247
-- Name: TABLE waiter_menu_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.waiter_menu_view TO administrators;
GRANT SELECT ON TABLE public.waiter_menu_view TO analysts;
GRANT SELECT ON TABLE public.waiter_menu_view TO waiters;


--
-- TOC entry 5158 (class 0 OID 0)
-- Dependencies: 248
-- Name: TABLE waiter_orders_view; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON TABLE public.waiter_orders_view TO administrators;
GRANT SELECT ON TABLE public.waiter_orders_view TO analysts;
GRANT SELECT,INSERT ON TABLE public.waiter_orders_view TO waiters;


--
-- TOC entry 2146 (class 826 OID 18318)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO administrators;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT USAGE ON SEQUENCES TO analysts;


--
-- TOC entry 2144 (class 826 OID 18319)
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON FUNCTIONS TO administrators;


--
-- TOC entry 2145 (class 826 OID 18317)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON TABLES TO administrators;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON TABLES TO analysts;


-- Completed on 2025-12-23 02:36:39

--
-- PostgreSQL database dump complete
--

\unrestrict BkY0T2MFk2IVa3Jvl4rjBauGBCLVuLzAgwiBIyG8pc8AceCenN2N4pYRlLAoB57

