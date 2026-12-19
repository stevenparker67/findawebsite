# Lighter UK essential-place searches
The existing UK amenity extract contains a large proportion of parking records.
The portable build now adds a compact secondary tile index and a small copy of
each tile's non-parking records. Pharmacy, hospital, police, doctors, stations,
toilets, libraries, and ATM searches request those smaller tiles, while parking
and sports searches continue as before. Legacy schema-1 clients and original
tiles still work, including open tabs from earlier releases.

The original OSM records, coverage, attribution and coordinates are unchanged.
The built manifest stores the compact tile counts, and the browser rejects a
tile if its returned count differs. No external geocoding or mapping API was
added. Extra static storage is limited to the non-parking subset; actual bandwidth
savings depend on location and category.
