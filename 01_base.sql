create table products(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users,
  name text not null check (btrim(name) <> ''),
  created_at timestamptz not null default now()
);
create unique index products_name on products(user_id, lower(regexp_replace(btrim(name),'\s+',' ','g')));

-- Cada compra es un lote con su propio costo (base del FIFO)
create table lots(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users,
  product_id uuid not null references products,
  request_id uuid not null unique,
  quantity int not null check (quantity > 0),
  remaining int not null check (remaining >= 0 and remaining <= quantity),
  unit_cost numeric(12,2) not null check (unit_cost >= 0),
  created_at timestamptz not null default now()
);

alter table products enable row level security;
alter table lots enable row level security;
create policy own_products on products for select using (user_id = auth.uid());
create policy own_lots on lots for select using (user_id = auth.uid());

create view stock with (security_invoker = true) as
  select p.id, p.name, coalesce(sum(l.remaining),0)::int as units
  from products p left join lots l on l.product_id = p.id group by p.id;

revoke all on products, lots, stock from anon, authenticated;
grant select on products, lots, stock to authenticated;

create function add_stock(p_request uuid, p_qty int, p_cost numeric,
  p_name text default null, p_product uuid default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_product;
begin
  if auth.uid() is null then raise exception 'Sin sesion'; end if;
  if exists(select 1 from lots where request_id = p_request) then return; end if;
  if v_id is null then
    insert into products(user_id,name) values(auth.uid(), btrim(p_name)) returning id into v_id;
  elsif not exists(select 1 from products where id = v_id and user_id = auth.uid()) then
    raise exception 'Mueble no encontrado';
  end if;
  insert into lots(user_id,product_id,request_id,quantity,remaining,unit_cost)
  values(auth.uid(), v_id, p_request, p_qty, p_qty, p_cost);
end $$;
revoke execute on function add_stock from public, anon;
grant execute on function add_stock to authenticated;
