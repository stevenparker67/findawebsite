-- Read-only example for reviewing premises capacity. No application is modified.
-- Proposed bakery rule only. Inputs below are entirely synthetic.
-- In a future queue integration feed only active or pending reservations,
-- exclude the applicant itself, and retain current approval/expiry checks.
with policy(trade, radius_miles, places) as (values ('bakery',1.0,5)),
occupants(id,trade,kind,town,lat,lon) as (
 select n,'bakery','physical','Town A',51.50+n*0.0001,0 from generate_series(1,5) n
 union all values (6,'bakery','mobile','Town A',51.54,0),
 (7,'bakery','online','Town A',51.54,0),(8,'plumbing','physical','Town A',51.54,0)
), applicants(label,trade,kind,town,lat,lon,expected) as (values
 ('same town, another neighbourhood','bakery','physical','Town A',51.54,0,'space'),
 ('across boundary, same cluster','bakery','physical','Town B',51.501,0,'wait'),
 ('no verified pin','bakery','physical','Town B',null,null,'review'),
 ('mobile coverage handled separately','bakery','mobile','Town A',51.50,0,'separate'),
 ('online excluded','bakery','online','UK Online',null,null,'separate'),
 ('unconfigured trade','plumbing','physical','Town A',51.54,0,'review')
), decisions as (
 select a.label,a.expected,case
 when a.kind in ('mobile','online') then 'separate'
 when a.kind is distinct from 'physical' or a.lat is null or a.lon is null or
      abs(a.lat)>90 or abs(a.lon)>180 or p.places is null then 'review'
 when (select count(distinct o.id) from occupants o
 where o.kind='physical' and o.trade=a.trade and
  7917.6*asin(sqrt(least(1.0,
  sin(radians(o.lat-a.lat)/2)^2+cos(radians(a.lat))*cos(radians(o.lat))*sin(radians(o.lon-a.lon)/2)^2
  )))<=p.radius_miles and o.lat is not null and o.lon is not null
 )>=p.places then 'wait' else 'space' end as decision
 from applicants a left join policy p using(trade)
)
select label,decision,decision=expected as passed from decisions order by label;
