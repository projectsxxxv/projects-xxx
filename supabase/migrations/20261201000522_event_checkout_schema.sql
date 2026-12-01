
create table public.events (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  title text not null,
  artist text not null default '',
  venue text not null default '',
  city text not null default '',
  address text not null default '',
  short_address text not null default '',
  instagram text not null default '',
  event_date date not null,
  event_time time without time zone not null,
  timezone text not null default 'America/Sao_Paulo',
  day_of_week text not null default '',
  description text not null default '',
  full_description text not null default '',
  min_age smallint not null default 18 check (min_age >= 0),
  media jsonb not null default '{}'::jsonb check (jsonb_typeof(media) = 'object'),
  page_content jsonb not null default '{}'::jsonb check (jsonb_typeof(page_content) = 'object'),
  status text not null default 'draft' check (status in ('draft', 'published', 'archived', 'cancelled')),
  sales_enabled boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.event_sections (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete restrict,
  name text not null,
  display_order smallint not null default 0 check (display_order >= 0),
  created_at timestamptz not null default now(),
  unique (event_id, name),
  unique (event_id, display_order)
);

create table public.ticket_types (
  id text primary key check (length(id) between 1 and 120),
  section_id uuid not null references public.event_sections(id) on delete restrict,
  title text not null,
  batch text not null default '',
  price_cents integer not null check (price_cents >= 0),
  fee_cents integer not null default 0 check (fee_cents >= 0),
  display_order smallint not null default 0 check (display_order >= 0),
  status text not null default 'active' check (status in ('active', 'sold_out', 'inactive')),
  max_per_order smallint not null default 5 check (max_per_order between 1 and 10),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (section_id, display_order)
);

create table public.event_checkout_settings (
  event_id uuid primary key references public.events(id) on delete restrict,
  coupon_code text,
  discount_basis_points integer not null default 0 check (discount_basis_points between 0 and 10000),
  pix_only boolean not null default true,
  insurance_cents integer not null default 0 check (insurance_cents >= 0),
  max_tickets_per_order smallint not null default 10 check (max_tickets_per_order between 1 and 10),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.orders (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete restrict,
  event_slug text not null,
  event_title text not null,
  event_date date not null,
  access_token_hash text not null check (access_token_hash ~ '^[0-9a-f]{64}$'),
  buyer_name text not null,
  buyer_email text not null,
  buyer_phone text not null,
  original_amount_cents integer not null check (original_amount_cents > 0),
  discount_amount_cents integer not null default 0 check (discount_amount_cents >= 0),
  insurance_amount_cents integer not null default 0 check (insurance_amount_cents >= 0),
  coupon_code text,
  amount_cents integer not null check (amount_cents >= 100),
  payment_provider text not null default 'pixvault' check (payment_provider = 'pixvault'),
  provider_charge_id text,
  pix_code text,
  status text not null default 'creating'
    check (status in ('creating', 'pending', 'paid', 'paid_unverified', 'gateway_error', 'failed', 'expired', 'cancelled')),
  paid_at timestamptz,
  payment_expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.order_items (
  order_id uuid not null references public.orders(id) on delete cascade,
  ticket_type_id text not null references public.ticket_types(id) on delete restrict,
  title_snapshot text not null,
  section_snapshot text not null,
  batch_snapshot text not null default '',
  unit_price_cents integer not null check (unit_price_cents >= 0),
  fee_cents integer not null check (fee_cents >= 0),
  quantity smallint not null check (quantity between 1 and 5),
  created_at timestamptz not null default now(),
  primary key (order_id, ticket_type_id)
);

create table public.tickets (
  id uuid primary key,
  order_id uuid not null references public.orders(id) on delete cascade,
  event_id uuid not null references public.events(id) on delete restrict,
  ticket_type_id text not null references public.ticket_types(id) on delete restrict,
  code text not null unique check (length(code) between 24 and 80),
  title text not null,
  event_title text not null,
  event_date date not null,
  status text not null default 'valid' check (status in ('valid', 'used', 'cancelled')),
  issued_at timestamptz not null default now(),
  used_at timestamptz
);

create index event_sections_event_order_idx on public.event_sections (event_id, display_order);
create index ticket_types_section_order_idx on public.ticket_types (section_id, display_order);
create index orders_event_created_idx on public.orders (event_id, created_at desc);
create index orders_status_created_idx on public.orders (status, created_at desc);
create unique index orders_provider_charge_id_uidx on public.orders (provider_charge_id) where provider_charge_id is not null;
create index order_items_ticket_type_idx on public.order_items (ticket_type_id);
create index tickets_order_idx on public.tickets (order_id);
create index tickets_event_status_idx on public.tickets (event_id, status, issued_at desc);
create index tickets_type_idx on public.tickets (ticket_type_id);

alter table public.events enable row level security;
alter table public.event_sections enable row level security;
alter table public.ticket_types enable row level security;
alter table public.event_checkout_settings enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.tickets enable row level security;

create policy events_public_read on public.events
  for select to anon, authenticated using (status = 'published' and sales_enabled);
create policy event_sections_public_read on public.event_sections
  for select to anon, authenticated using (exists (
    select 1 from public.events e
    where e.id = event_id and e.status = 'published' and e.sales_enabled
  ));
create policy ticket_types_public_read on public.ticket_types
  for select to anon, authenticated using (status = 'active' and exists (
    select 1 from public.event_sections s join public.events e on e.id = s.event_id
    where s.id = section_id and e.status = 'published' and e.sales_enabled
  ));
create policy event_checkout_settings_public_read on public.event_checkout_settings
  for select to anon, authenticated using (exists (
    select 1 from public.events e
    where e.id = event_id and e.status = 'published' and e.sales_enabled
  ));

grant usage on schema public to anon, authenticated, service_role;
revoke all on table public.events, public.event_sections, public.ticket_types,
  public.event_checkout_settings, public.orders, public.order_items, public.tickets
  from public, anon, authenticated, service_role;
grant select on table public.events, public.event_sections, public.ticket_types,
  public.event_checkout_settings to anon, authenticated;
grant select, insert, update, delete on table public.events, public.event_sections,
  public.ticket_types, public.event_checkout_settings, public.orders,
  public.order_items, public.tickets to service_role;

alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  revoke execute on functions from public, anon, authenticated, service_role;

create function public.create_checkout_order(p_order jsonb, p_items jsonb)
returns uuid language plpgsql security definer set search_path = ''
as $function$
declare
  v_order_id uuid := (p_order->>'id')::uuid;
  v_event_id uuid := (p_order->>'event_id')::uuid;
  v_event_title text;
  v_event_slug text;
  v_event_date date;
  v_coupon_code text;
  v_discount_basis_points integer;
  v_insurance_unit_cents integer;
  v_max_tickets smallint;
  v_discount_amount bigint;
  v_insurance_amount integer := coalesce((p_order->>'insurance_amount_cents')::integer, 0);
  v_amount bigint;
  v_item_count integer;
  v_ticket_quantity integer;
  v_original_amount bigint;
begin
  if jsonb_typeof(p_order) <> 'object' or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20 then
    raise exception 'invalid_checkout_payload' using errcode = '22023';
  end if;

  select e.title, e.slug, e.event_date, c.coupon_code, c.discount_basis_points,
    c.insurance_cents, c.max_tickets_per_order
    into v_event_title, v_event_slug, v_event_date, v_coupon_code,
      v_discount_basis_points, v_insurance_unit_cents, v_max_tickets
  from public.events e join public.event_checkout_settings c on c.event_id = e.id
  where e.id = v_event_id and e.status = 'published' and e.sales_enabled
  for share of e, c;

  if not found then raise exception 'event_unavailable' using errcode = 'P0002'; end if;
  if (p_order->>'coupon_code') is distinct from v_coupon_code then
    raise exception 'checkout_promotion_changed' using errcode = '22023';
  end if;
  if v_insurance_amount not in (0, v_insurance_unit_cents) then
    raise exception 'invalid_insurance_amount' using errcode = '22023';
  end if;

  perform tt.id
  from jsonb_to_recordset(p_items) as line(ticket_type_id text, quantity integer, unit_price_cents integer, fee_cents integer)
  join public.ticket_types tt on tt.id = line.ticket_type_id
  join public.event_sections s on s.id = tt.section_id and s.event_id = v_event_id
  where tt.status = 'active'
  for share of tt;

  select count(*), coalesce(sum(line.quantity), 0),
    coalesce(sum((tt.price_cents::bigint + tt.fee_cents::bigint) * line.quantity), 0)
    into v_item_count, v_ticket_quantity, v_original_amount
  from jsonb_to_recordset(p_items) as line(ticket_type_id text, quantity integer, unit_price_cents integer, fee_cents integer)
  join public.ticket_types tt on tt.id = line.ticket_type_id
  join public.event_sections s on s.id = tt.section_id and s.event_id = v_event_id
  where tt.status = 'active' and line.quantity between 1 and least(tt.max_per_order, 5)
    and line.unit_price_cents = tt.price_cents and line.fee_cents = tt.fee_cents;

  if v_item_count <> jsonb_array_length(p_items)
     or v_item_count <> (select count(distinct line.ticket_type_id)
       from jsonb_to_recordset(p_items) as line(ticket_type_id text, quantity integer, unit_price_cents integer, fee_cents integer))
     or v_ticket_quantity > v_max_tickets then
    raise exception 'ticket_selection_changed' using errcode = '22023';
  end if;
  if v_original_amount < 1 or v_original_amount > 2147483647 then
    raise exception 'invalid_order_amount' using errcode = '22003';
  end if;

  v_discount_amount := round(v_original_amount::numeric * v_discount_basis_points / 10000);
  v_amount := v_original_amount - v_discount_amount + v_insurance_amount;
  if v_amount < 100 or v_amount > 2147483647 then
    raise exception 'invalid_order_amount' using errcode = '22003';
  end if;

  insert into public.orders (
    id, event_id, event_slug, event_title, event_date, access_token_hash,
    buyer_name, buyer_email, buyer_phone, original_amount_cents,
    discount_amount_cents, insurance_amount_cents, coupon_code, amount_cents,
    payment_provider, status
  ) values (
    v_order_id, v_event_id, v_event_slug, v_event_title, v_event_date,
    p_order->>'access_token_hash', p_order->>'buyer_name',
    p_order->>'buyer_email', p_order->>'buyer_phone',
    v_original_amount::integer, v_discount_amount::integer,
    v_insurance_amount, v_coupon_code, v_amount::integer, 'pixvault', 'creating'
  );

  insert into public.order_items (
    order_id, ticket_type_id, title_snapshot, section_snapshot, batch_snapshot,
    unit_price_cents, fee_cents, quantity
  )
  select v_order_id, tt.id, tt.title, s.name, tt.batch,
    tt.price_cents, tt.fee_cents, line.quantity
  from jsonb_to_recordset(p_items) as line(ticket_type_id text, quantity integer, unit_price_cents integer, fee_cents integer)
  join public.ticket_types tt on tt.id = line.ticket_type_id
  join public.event_sections s on s.id = tt.section_id and s.event_id = v_event_id;

  return v_order_id;
end;
$function$;

create function public.confirm_paid_order(p_order_id uuid, p_paid_amount_cents integer, p_tickets jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_order public.orders%rowtype;
  v_expected_ticket_count integer;
  v_valid_ticket_count integer;
  v_tickets jsonb;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode = 'P0002'; end if;

  if v_order.status = 'paid' then
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', t.id, 'code', t.code, 'title', t.title,
      'eventTitle', t.event_title, 'eventDate', to_char(t.event_date, 'DD/MM/YYYY'),
      'issuedAt', t.issued_at
    ) order by t.issued_at, t.id), '[]'::jsonb)
    into v_tickets from public.tickets t where t.order_id = p_order_id;
    return jsonb_build_object('status', 'paid', 'tickets', v_tickets);
  end if;

  if p_paid_amount_cents is distinct from v_order.amount_cents then
    update public.orders set status = 'paid_unverified', updated_at = now()
    where id = p_order_id and status in ('creating', 'pending', 'paid_unverified');
    return jsonb_build_object('status', 'paid_unverified', 'tickets', '[]'::jsonb);
  end if;
  if v_order.status not in ('creating', 'pending', 'paid_unverified') then
    return jsonb_build_object('status', v_order.status, 'tickets', '[]'::jsonb);
  end if;

  select coalesce(sum(quantity), 0) into v_expected_ticket_count
  from public.order_items where order_id = p_order_id;
  if jsonb_typeof(p_tickets) <> 'array' or jsonb_array_length(p_tickets) <> v_expected_ticket_count then
    raise exception 'ticket_issue_count_mismatch' using errcode = '22023';
  end if;
  select count(*) into v_valid_ticket_count
  from jsonb_array_elements(p_tickets) as item(data)
  join public.order_items oi on oi.order_id = p_order_id
    and oi.ticket_type_id = item.data->>'ticketTypeId';
  if v_valid_ticket_count <> v_expected_ticket_count then
    raise exception 'ticket_type_mismatch' using errcode = '22023';
  end if;

  update public.orders set status = 'paid', paid_at = coalesce(paid_at, now()), updated_at = now()
  where id = p_order_id;
  insert into public.tickets (
    id, order_id, event_id, ticket_type_id, code, title, event_title, event_date
  )
  select (item.data->>'id')::uuid, p_order_id, v_order.event_id, oi.ticket_type_id,
    item.data->>'code', oi.title_snapshot, v_order.event_title, v_order.event_date
  from jsonb_array_elements(p_tickets) as item(data)
  join public.order_items oi on oi.order_id = p_order_id
    and oi.ticket_type_id = item.data->>'ticketTypeId';

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', t.id, 'code', t.code, 'title', t.title,
    'eventTitle', t.event_title, 'eventDate', to_char(t.event_date, 'DD/MM/YYYY'),
    'issuedAt', t.issued_at
  ) order by t.issued_at, t.id), '[]'::jsonb)
  into v_tickets from public.tickets t where t.order_id = p_order_id;
  return jsonb_build_object('status', 'paid', 'tickets', v_tickets);
end;
$function$;

revoke all on function public.create_checkout_order(jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.confirm_paid_order(uuid, integer, jsonb) from public, anon, authenticated;
grant execute on function public.create_checkout_order(jsonb, jsonb) to service_role;
grant execute on function public.confirm_paid_order(uuid, integer, jsonb) to service_role;

do $seed_data$
declare
  v_catalog jsonb := $catalog${"promo":{"couponCode":"NOPIX","discountPercent":0.3,"pixOnly":true,"insuranceCents":1265},"events":[{"venue":"Greenvalley","slug":"artbat-no-greenvalley","image":"/imagens/brazil 1 v5 4x5 greenvalley (1).avif","heroBg":"./assets/artbat-bg.jpg","heroArt":"./assets/artbat-hero.png","flyerImage":"./assets/artbat-flyer.jpg","mapImage":"./assets/mapa-greenvalley.jpg","videoUrl":"/imagens/video/greenvalley_experience_web.mp4","videoPoster":"/imagens/video/greenvalley_video_poster.jpg","address":"Rua Antônio Lopes Gonçalves Bastos, 1083, Rio Pequeno - Camboriú, SC - CEP: 88343-412","shortAddress":"Rua Antônio Lopes Gonçalves...","city":"Camboriú, SC","instagram":"@greenvalleybr","description":"O aguardado retorno de ARTBAT ao Greenvalley já tem data marcada.","fullDescription":"O Greenvalley recebe ARTBAT no dia 02 de janeiro, em Camboriú (SC). Formado por Artur e Batish, o duo de Kyiv é um dos nomes mais requisitados da música eletrônica mundial: eleito Mixmag Stars of the Year, Breakthrough Artist no Ibiza DJ Awards e #1 do ranking geral de artistas mais vendidos da Beatport.\n\nCom residência Future Rave no Hï Ibiza, set icônico do Cercle no Pão de Açúcar e passagens por EDC, Tomorrowland, Coachella e Time Warp, o duo soma colaborações com David Guetta e Idris Elba, além de comandar o selo UPPERGROUND desde 2021. Esta será a terceira apresentação de ARTBAT no Greenvalley.","date":"02/01/2027","dayOfWeek":"Sábado","artist":"ARTBAT","sections":[{"name":"Frontstage - Social","tickets":[{"id":"artbat_front_soc_m","title":"Frontstage - Masculino (Social)","batch":"4º LOTE + 1KG DE ALIMENTO","priceCents":24000,"feeCents":3600},{"id":"artbat_front_soc_f","title":"Frontstage - Feminino (Social)","batch":"3º LOTE + 1KG DE ALIMENTO","priceCents":21000,"feeCents":3150}]},{"name":"Frontstage - Meia","tickets":[{"id":"artbat_front_meia_m","title":"Frontstage - Masculino (Meia)","batch":"4º LOTE","priceCents":22000,"feeCents":3300},{"id":"artbat_front_meia_f","title":"Frontstage - Feminino (Meia)","batch":"3º LOTE","priceCents":19000,"feeCents":2850}]},{"name":"Frontstage - Inteira","tickets":[{"id":"artbat_front_int_m","title":"Frontstage - Masculino (Inteira)","batch":"4º LOTE","priceCents":44000,"feeCents":6600},{"id":"artbat_front_int_f","title":"Frontstage - Feminino (Inteira)","batch":"3º LOTE","priceCents":38000,"feeCents":5700}]},{"name":"Área VIP","tickets":[{"id":"artbat_vip_m","title":"Área VIP - Masculino","batch":"3º LOTE","priceCents":43000,"feeCents":6450},{"id":"artbat_vip_f","title":"Área VIP - Feminino","batch":"3º LOTE","priceCents":43000,"feeCents":6450}]},{"name":"Backstage","tickets":[{"id":"artbat_back_m","title":"Backstage - Masculino","batch":"4º LOTE","priceCents":60000,"feeCents":9000},{"id":"artbat_back_f","title":"Backstage - Feminino","batch":"3º LOTE","priceCents":55000,"feeCents":8250}]}],"time":"22:00H","minAge":18,"title":"ARTBAT no Greenvalley"},{"venue":"Greenvalley","slug":"pawsa-19-year-anniversary","image":"/imagens/GV-ANNIVERSARY2 (1).avif","flyerImage":"/imagens/GV-ANNIVERSARY2 (1).avif","mapImage":"./assets/mapa-greenvalley.jpg","videoUrl":"/imagens/video/greenvalley_experience_web.mp4","videoPoster":"/imagens/video/greenvalley_video_poster.jpg","address":"Rua Antônio Lopes Gonçalves Bastos, 1083, Rio Pequeno - Camboriú, SC - CEP: 88343-412","shortAddress":"Rua Antônio Lopes Gonçalves...","city":"Camboriú, SC","instagram":"@greenvalleybr","description":"A celebração do aniversário do NOSSO Club com um dos maiores nomes do tech-house mundial.","fullDescription":"Há 19 anos, essa história é escrita por momentos inesquecíveis, grandes encontros e celebrações únicas no melhor club do mundo. No dia 21 de Novembro, comemoramos o 19º aniversário do Greenvalley com um dos grandes fenômenos do tech-house mundial: PAWSA!\n\nPrepare-se para uma noite histórica com a atmosfera inconfundível do Greenvalley, cenografia exclusiva e o sound system impecável que colocou o club no topo global.","date":"21/11/2026","dayOfWeek":"Sábado","artist":"PAWSA","sections":[{"name":"Frontstage - Social","tickets":[{"id":"pawsa_front_soc_m","title":"Frontstage - Masculino (Social)","batch":"3º LOTE + 1KG DE ALIMENTO","priceCents":22000,"feeCents":3300},{"id":"pawsa_front_soc_f","title":"Frontstage - Feminino (Social)","batch":"2º LOTE + 1KG DE ALIMENTO","priceCents":19000,"feeCents":2850}]},{"name":"Frontstage - Meia","tickets":[{"id":"pawsa_front_meia_m","title":"Frontstage - Masculino (Meia)","batch":"3º LOTE","priceCents":20000,"feeCents":3000},{"id":"pawsa_front_meia_f","title":"Frontstage - Feminino (Meia)","batch":"2º LOTE","priceCents":17000,"feeCents":2550}]},{"name":"Frontstage - Inteira","tickets":[{"id":"pawsa_front_int_m","title":"Frontstage - Masculino (Inteira)","batch":"3º LOTE","priceCents":40000,"feeCents":6000},{"id":"pawsa_front_int_f","title":"Frontstage - Feminino (Inteira)","batch":"2º LOTE","priceCents":34000,"feeCents":5100}]},{"name":"Área VIP","tickets":[{"id":"pawsa_vip_m","title":"Área VIP - Masculino","batch":"2º LOTE","priceCents":39000,"feeCents":5850},{"id":"pawsa_vip_f","title":"Área VIP - Feminino","batch":"2º LOTE","priceCents":39000,"feeCents":5850}]},{"name":"Backstage","tickets":[{"id":"pawsa_back_m","title":"Backstage - Masculino","batch":"3º LOTE","priceCents":55000,"feeCents":8250},{"id":"pawsa_back_f","title":"Backstage - Feminino","batch":"2º LOTE","priceCents":50000,"feeCents":7500}]}],"time":"22:00H","minAge":18,"title":"Greenvalley 19 Year Anniversary with PAWSA"}],"defaultEvent":"artbat-no-greenvalley"}$catalog$::jsonb;
begin
  insert into public.events (
    slug, title, artist, venue, city, address, short_address, instagram,
    event_date, event_time, timezone, day_of_week, description, full_description,
    min_age, media, page_content, status, sales_enabled
  )
  select value->>'slug', value->>'title', coalesce(value->>'artist',''),
    coalesce(value->>'venue',''), coalesce(value->>'city',''),
    coalesce(value->>'address',''), coalesce(value->>'shortAddress',''),
    coalesce(value->>'instagram',''), to_date(value->>'date','DD/MM/YYYY'),
    regexp_replace(value->>'time','[^0-9:]','','g')::time,
    'America/Sao_Paulo', coalesce(value->>'dayOfWeek',''),
    coalesce(value->>'description',''), coalesce(value->>'fullDescription',''),
    coalesce((value->>'minAge')::smallint,18),
    jsonb_strip_nulls(jsonb_build_object(
      'image',value->'image','heroBg',value->'heroBg','heroArt',value->'heroArt',
      'flyerImage',value->'flyerImage','mapImage',value->'mapImage',
      'videoUrl',value->'videoUrl','videoPoster',value->'videoPoster'
    )),
    value - array['slug','title','artist','venue','city','address','shortAddress','instagram',
      'date','time','dayOfWeek','description','fullDescription','minAge','image','heroBg',
      'heroArt','flyerImage','mapImage','videoUrl','videoPoster','sections']::text[],
    'published', true
  from jsonb_array_elements(v_catalog->'events') as item(value)
  on conflict (slug) do update set title=excluded.title, artist=excluded.artist,
    venue=excluded.venue, city=excluded.city, address=excluded.address,
    short_address=excluded.short_address, instagram=excluded.instagram,
    event_date=excluded.event_date, event_time=excluded.event_time,
    day_of_week=excluded.day_of_week, description=excluded.description,
    full_description=excluded.full_description, min_age=excluded.min_age,
    media=excluded.media, page_content=excluded.page_content,
    status=excluded.status, sales_enabled=excluded.sales_enabled, updated_at=now();

  insert into public.event_sections (event_id, name, display_order)
  select e.id, section.value->>'name', (section.position-1)::smallint
  from jsonb_array_elements(v_catalog->'events') as item(value)
  join public.events e on e.slug=item.value->>'slug'
  cross join lateral jsonb_array_elements(item.value->'sections') with ordinality as section(value,position)
  on conflict (event_id,name) do update set display_order=excluded.display_order;

  insert into public.ticket_types (
    id, section_id, title, batch, price_cents, fee_cents, display_order, status, max_per_order
  )
  select ticket.value->>'id', s.id, ticket.value->>'title',
    coalesce(ticket.value->>'batch',''), (ticket.value->>'priceCents')::integer,
    coalesce((ticket.value->>'feeCents')::integer,0), (ticket.position-1)::smallint, 'active', 5
  from jsonb_array_elements(v_catalog->'events') as item(value)
  join public.events e on e.slug=item.value->>'slug'
  cross join lateral jsonb_array_elements(item.value->'sections') as section(value)
  join public.event_sections s on s.event_id=e.id and s.name=section.value->>'name'
  cross join lateral jsonb_array_elements(section.value->'tickets') with ordinality as ticket(value,position)
  on conflict (id) do update set section_id=excluded.section_id, title=excluded.title,
    batch=excluded.batch, price_cents=excluded.price_cents, fee_cents=excluded.fee_cents,
    display_order=excluded.display_order, status=excluded.status, updated_at=now();

  insert into public.event_checkout_settings (
    event_id, coupon_code, discount_basis_points, pix_only, insurance_cents, max_tickets_per_order
  )
  select e.id, upper(v_catalog->'promo'->>'couponCode'),
    round(coalesce((v_catalog->'promo'->>'discountPercent')::numeric,0)*10000)::integer,
    coalesce((v_catalog->'promo'->>'pixOnly')::boolean,true),
    coalesce((v_catalog->'promo'->>'insuranceCents')::integer,0), 10
  from jsonb_array_elements(v_catalog->'events') as item(value)
  join public.events e on e.slug=item.value->>'slug'
  on conflict (event_id) do update set coupon_code=excluded.coupon_code,
    discount_basis_points=excluded.discount_basis_points, pix_only=excluded.pix_only,
    insurance_cents=excluded.insurance_cents, max_tickets_per_order=excluded.max_tickets_per_order,
    updated_at=now();
end;
$seed_data$;
