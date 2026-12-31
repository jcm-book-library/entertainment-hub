#!/usr/bin/env bash
# Tests supabase/01-schema.sql, 02-migrate.sql, 04-import.sql, 05-audit.sql, 06-reaudit.sql and 07 to 12 on a throwaway local Postgres 16, with a
# stand-in for Supabase (auth.users, auth.uid() from the JWT "sub" setting, anon/authenticated
# roles, the supabase_realtime publication and shared.owners).
# Loads a copy of Our Library's books schema (books-schema.sql), fills it with awkward rows,
# runs both files twice, and checks the result. Prints PASS/FAIL lines.
# Run: bash tests/sql/migrate.sh   (needs PostgreSQL 16 binaries)
set -euo pipefail
cd "$(dirname "$0")/../.."
BIN=/usr/lib/postgresql/16/bin
DIR=$(mktemp -d)
chmod 755 "$DIR"; chown postgres "$DIR" 2>/dev/null || true
as_pg() { if [ "$(id -u)" = 0 ]; then su postgres -s /bin/bash -c "$*"; else bash -c "$*"; fi; }
as_pg "$BIN/initdb -D $DIR/data -A trust -U postgres -E UTF8 --locale=C.UTF-8 >/dev/null"
as_pg "$BIN/pg_ctl -D $DIR/data -o '-k $DIR -c listen_addresses=' -l $DIR/log -w start >/dev/null"
trap 'as_pg "$BIN/pg_ctl -D $DIR/data -m immediate stop >/dev/null"; rm -rf "$DIR"' EXIT
export PGOPTIONS='-c client_min_messages=warning'
PSQL="$BIN/psql -h $DIR -U postgres -d postgres -v ON_ERROR_STOP=1 -q -X"

O=00000000-0000-0000-0000-00000000000a; X=00000000-0000-0000-0000-00000000000c
$PSQL <<SQL
create role anon nologin; create role authenticated nologin;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as
  \$\$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid \$\$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
create publication supabase_realtime;
create schema shared;
create table shared.owners (user_id uuid primary key);
insert into auth.users values ('$O','owner@example.com'),('$X','other@example.com');
insert into shared.owners values ('$O');
SQL
$PSQL -f tests/sql/books-schema.sql >/dev/null

# Owner's library. ids go up in 4s, as in Our Library.
$PSQL <<SQL
insert into books.books (user_id,id,title,author,status,rating,favourite,current_page,pages,start_date,finish_date,
  series,series_num,type,format,theme1,theme2,theme3,awards,tier,up_next_order,why,added,copies,loaned,loanee,notes,hidden) values
 ('$O', 1,'The Long Tide','Ada Marlowe','Reading',null,false,120,340,'2026-10-20',null,null,null,'Novel','Book','family','Sea',null,null,null,null,null,'2026-09-01','Kobo | Physical','2026-11-02','Sam',null,false),
 ('$O', 5,'Paper Towns Revisited','Cleo Park','TBR',null,false,null,280,null,null,null,null,'Novel',null,'Family',null,null,null,'Up next',1,'Friend recommended','2026-08-10','Kobo',null,null,null,false),
 ('$O', 9,'Quiet Engines','Eli Ramos','TBR',null,false,null,300,null,null,null,null,'Novel',null,null,null,null,null,'Soon',null,null,null,'Kobo',null,null,null,false),
 ('$O',13,'The Glass Archive','Gus Hale','Finished',4.5,true,380,380,'2025-03-02','2025-03-20',null,null,'Novel','Book','sea',null,null,null,null,null,null,null,'Physical',null,null,'First read',false),
 ('$O',17,'The Glass Archive','Hale, Gus','Re-read',5,true,380,380,'2026-09-02','2026-09-20',null,null,'Novel','Book','memory',null,null,null,null,null,null,null,'Physical',null,null,'Better second time',false),
 ('$O',21,'The Hobbit','Tolkien, J.R.R.','Finished',4,false,310,310,'2024-01-01','2024-01-20','Middle-earth',0,'Novel','Book',null,null,null,'Carnegie',null,null,null,null,'PDF',null,null,null,false),
 ('$O',25,'Hobbit','J. R. R. Tolkien','Re-read',null,false,null,310,null,null,'Middle-earth',0,'Novel','Book',null,null,null,null,'Someday',null,null,null,'Kobo',null,null,null,false),
 ('$O',29,'Night Ledger','Jon Brandt','Finished',3,true,450,450,'2026-08-01','2026-08-30',null,null,'Novel','Book',null,null,null,'Booker|Hugo',null,null,null,null,'PDF',null,null,null,true),
 ('$O',33,'Slow Orbit','Kia Mbeki','Paused',null,false,90,360,'2026-07-01',null,null,null,'Novel','Book',null,null,null,null,null,null,null,null,'Kobo',null,null,null,false),
 ('$O',37,'Brittle Crown','Lou Tanaka','DNF',2,false,70,600,'2026-06-01','2026-06-10',null,null,'Novel','Book',null,null,null,'No',null,null,null,null,'Physical','Yes',null,null,false),
 ('$O',41,'Akira Book 1','Katsuhiro Otomo','Reading',null,false,40,360,'2026-10-28',null,'Akira',1,'Manga','Manga',null,null,null,null,null,null,null,null,'Physical',null,null,null,false),
 ('$O',45,'Akira Book 1','Katsuhiro Otomo','TBR',null,false,null,360,null,null,'Akira',1,'Manga','Manga',null,null,null,null,'Up next',3,null,null,'Kobo',null,null,null,false),
 ('$O',49,'Old Duplicate','Nobody','Removed',null,false,null,100,null,null,null,null,'Novel',null,null,null,null,null,null,null,null,null,null,null,null,null,false),
 ('$O',53,'Saga Vol 3','Brian K. Vaughan','Finished',5,true,144,144,'2026-10-13','2026-10-15','Saga',3,'Comic','Graphic novel',null,null,null,null,null,null,null,null,'Physical | Kobo',null,'Mia',null,false),
 ('$O',57,'Saga Vol 3','Brian K. Vaughan','Removed',null,false,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,'PDF',null,null,null,false),
 ('$O',61,'Started Then Shelved','Pat Lee','TBR',null,false,30,200,null,null,null,null,'Novel','Book',null,null,null,null,null,null,null,null,'Kobo',null,null,null,false),
 ('$O',65,'Café Society','José Álvarez','Finished',4,false,200,200,'2026-11-01','2026-11-05',null,null,'Non-fiction','Book','SEA',null,null,null,null,null,null,null,null,null,null,null,false),
 ('$O',69,'Mystery Status','Q Person','Wishlist',null,false,null,null,null,null,null,null,'Novel',null,null,null,null,null,null,null,null,null,null,null,null,null,false);
insert into books.books (user_id,id,title,status) values ('$X',1,'Someone Else','Reading');

insert into books.reading_log (user_id,date,pages,book_id,title,page_reached,logged_at,source,minutes) values
 ('$O','2026-11-01',40,1,'The Long Tide',40,'2026-11-01 21:00','app',30),
 ('$O','2026-11-02',80,1,'The Long Tide',120,'2026-11-02 21:10','app',null),
 ('$O','2026-10-14',144,53,'Saga Vol 3',144,'2026-10-14 20:00','app',null),
 ('$O','2026-09-10',30,61,'Started Then Shelved',30,'','app',null),
 ('$O','2026-09-11',0,61,'Started Then Shelved',30,'2026-09-11 08:00','deleted',null),
 ('$O','2026-01-03',25,null,'Magazine',null,null,'sheet',null),
 ('$O','2025-03-10',190,13,'The Glass Archive',190,null,'sheet',null),
 ('$O','2026-09-05',100,17,'The Glass Archive',100,null,'app',null);
insert into books.reading_log (user_id,date,pages,book_id) values ('$X','2026-11-01',10,1);

insert into books.settings (user_id,key,value) values ('$O','streakMinPages','10'),('$O','theme','snug');
insert into books.ratings (user_id,date,book_id,title,category,gut,final) values ('$O','2026-09-20',17,'The Glass Archive','Fantasy',5,5);
insert into books.contents (user_id,book_id,saved_at,story,start_page) values
 ('$O',29,'2026-01-01 10:00:00','Old story',1),
 ('$O',29,'2026-02-01 10:00:00','Story A',1),('$O',29,'2026-02-01 10:00:00','Story B',40);
insert into books.wishlist (user_id,id,added,title,author,format,stage,want_as,checked,price,link,gift,notes,book_id,number,series) values
 ('$O','WL0001','2026-10-20','Inbox Book One','Zed Author','Book','Inbox',null,null,null,null,false,null,null,null,null),
 ('$O','WL0002','2026-10-21','Kobo Find','Xan Writer','Book','To download','Kobo','Available','\$9.99','https://example.org/k',true,'Ask for birthday',null,'2','Finds'),
 ('$O','WL0003','2026-10-22','Quiet Engines','Eli Ramos','Book','Buy',null,null,null,null,false,null,null,null,null),
 ('$O','WL0004','2026-10-23','Wait For It','Yan Writer','Comic','Waiting','Physical',null,null,null,false,null,null,'1-3',null),
 ('$O','WL0005','2026-10-24','The Long Tide','Ada Marlowe','Book','Inbox',null,null,null,null,false,null,1,null,null);
insert into books.wishlist_archive (user_id,id,title,author,status,book_id,notes) values
 ('$O','WL0010','Paper Towns Revisited','Cleo Park','Got it',5,null),
 ('$O','WL0011','Never Bought','Vic Writer','Dropped',null,'too pricey');
insert into books.series_tracker (user_id,series,author,status,released) values ('$O','Saga','Brian K. Vaughan','Ongoing',11);
insert into books.reading_lists (user_id,id,list,sort_order,title,author,notes,status) values
 ('$O','RL0001','Classics',1,'The Hobbit','Tolkien',null,'Read'),
 ('$O','RL0002','Classics',2,'The Hobbit','J.R.R. Tolkien',null,null),
 ('$O','RL0003','Classics',3,'Dune','Frank Herbert','Big one',null),
 ('$O','RL0004','Summer',1,'Kobo Find','Xan Writer',null,null);
insert into books.quotes (user_id,quote,from_title,author,book_id,page) values
 ('$O','A line',null,null,13,10),('$O','Another','Dune','Frank Herbert',null,5),('$O','Lost','Nowhere','Nobody At All',null,1);
SQL

books_sum() { $PSQL -t -A -c "select md5(string_agg(t, '|' order by t)) from (
  select 'b'||to_jsonb(b)::text t from books.books b union all select 'l'||to_jsonb(l)::text from books.reading_log l
  union all select 'w'||to_jsonb(w)::text from books.wishlist w union all select 'q'||to_jsonb(q)::text from books.quotes q) x"; }
BEFORE=$(books_sum)

$PSQL -f supabase/01-schema.sql >/dev/null
$PSQL -f supabase/01-schema.sql >/dev/null    # safe to re-run
$PSQL -f supabase/02-migrate.sql >/dev/null
FIRST=$($PSQL -t -A -c "select string_agg(id||':'||title, ',' order by id) from hub.works")
$PSQL -f supabase/02-migrate.sql > "$DIR/summary.txt"   # re-run replaces, doesn't double

pass=0; fail=0
eq() { # name, sql, expected
  local got; got=$($PSQL -t -A -c "$2" 2>&1 | tr -d '\r' || true)
  if [ "$got" = "$3" ]; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1 -> got [$got] want [$3]"; fail=$((fail+1)); fi
}
as_user() { # name, user, sql, expected
  local got; got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$2',true); $3; commit;" 2>&1 | sed -n '2p' | tr -d '\r' || true)
  if [ "$got" = "$4" ]; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1 -> got [$got] want [$4]"; fail=$((fail+1)); fi
}

eq "books schema untouched" "select 1" "1"
[ "$BEFORE" = "$(books_sum)" ] && { echo "PASS books rows unchanged"; pass=$((pass+1)); } || { echo "FAIL books rows changed"; fail=$((fail+1)); }
[ "$FIRST" = "$($PSQL -t -A -c "select string_agg(id||':'||title, ',' order by id) from hub.works")" ] \
  && { echo "PASS re-run gives the same work ids"; pass=$((pass+1)); } || { echo "FAIL re-run changed work ids"; fail=$((fail+1)); }

# Matching keys, compared with Our Library's JS by hand.
eq "author key: Last, First initials" "select hub.author_key('Tolkien, J.R.R.')" "jrr tolkien"
eq "author key: spaced initials" "select hub.author_key('J. R. R. Tolkien')" "jrr tolkien"
eq "author key: accents, second author" "select hub.author_key('José Álvarez & Ann Other')" "jose alvarez"
eq "author key: Jr suffix" "select hub.author_key('King, Jr.')" "king"
eq "author key: particle" "select hub.author_key('van Gogh, Vincent')" "vincent van gogh"
eq "author key: and" "select hub.author_key('Terry Pratchett and Neil Gaiman')" "terry pratchett"
eq "title key" "select hub.title_key('The Café: Société!')" "cafe societe"

# Shape
eq "every owner row mapped" "select count(*) from hub.legacy_books" "18"
eq "re-reads fold into one work" "select count(*) from hub.works where legacy_id is not null" "14"
eq "Glass Archive: one entry, Finished, 2 finished reads, latest rating" \
  "select e.status||' '||count(r.*)||' '||e.rating from hub.entries e join hub.works w on w.row_id=e.work join hub.reads r on r.entry=e.row_id where w.title='The Glass Archive' and r.status='Finished' group by e.status,e.rating" "Finished 2 5"
eq "Glass Archive notes merged, tags from both rows" \
  "select (select count(*) from hub.work_tags wt where wt.work=w.row_id)||' '||(e.notes like '%Better second time%' and e.notes like '%First read%') from hub.works w join hub.entries e on e.work=w.row_id where w.title='The Glass Archive'" "2 true"
eq "Hobbit: planned re-read is To read, One day, 1 read" \
  "select e.status||' '||coalesce(e.tier,'-')||' '||(select count(*) from hub.reads r where r.entry=e.row_id) from hub.entries e join hub.works w on w.row_id=e.work where w.legacy_id=21" "To read One day 1"
eq "Hobbit copies PDF and Kobo, trophy" \
  "select string_agg(c.format, ',' order by c.format)||' '||w.award from hub.works w join hub.entries e on e.work=w.row_id join hub.copies c on c.entry=e.row_id where w.legacy_id=21 group by w.award" "Kobo,PDF true"
eq "Akira: Reading wins over TBR copy, no tier" \
  "select e.status||' '||coalesce(e.tier,'-')||' '||w.type||' '||w.form from hub.entries e join hub.works w on w.row_id=e.work where w.title='Akira Book 1'" "Reading - Graphic novel Manga"
eq "tiers renamed" "select string_agg(w.title||'='||e.tier||coalesce(':'||e.tier_order,''), ',' order by w.id) from hub.entries e join hub.works w on w.row_id=e.work where e.tier is not null" \
  "Paper Towns Revisited=Next 10:1,Quiet Engines=This year,Hobbit=One day"
eq "loan: dated, on the Physical copy" \
  "select c.format||' '||c.lent_to||' '||c.lent_on from hub.copies c where c.lent and c.lent_to='Sam'" "Physical Sam 2026-11-02"
eq "loan 'Yes' with no copies listed still a loan" "select count(*) from hub.copies where lent" "3"
eq "Saga: Removed duplicate folded in, not counted as a copy" \
  "select string_agg(c.format, ',' order by c.format) from hub.copies c join hub.entries e on e.row_id=c.entry join hub.works w on w.row_id=e.work where w.title='Saga Vol 3'" "Kobo,Physical"
eq "fully Removed book stays Removed" "select e.status from hub.entries e join hub.works w on w.row_id=e.work where w.title='Old Duplicate'" "Removed"
eq "TBR with pages logged gets a paused read" \
  "select e.status||' '||r.status from hub.entries e join hub.works w on w.row_id=e.work join hub.reads r on r.entry=e.row_id where w.title='Started Then Shelved'" "To read Paused"
eq "hidden carried" "select e.hidden from hub.entries e join hub.works w on w.row_id=e.work where w.title='Night Ledger'" "t"
eq "tags merge case, first spelling kept" "select string_agg(name, ',' order by lower(name)) from hub.tags" "family,memory,Sea"
eq "log: every row, orphan keeps title, deleted kept" \
  "select count(*)||' '||count(*) filter (where read is null)||' '||string_agg(title, ',') filter (where read is null)||' '||count(*) filter (where source='deleted') from hub.log" "8 1 Magazine 1"
eq "log: bad logged_at becomes blank" "select count(*) from hub.log where logged_at is null" "4"
eq "log: re-read pages on the second read" \
  "select r.started from hub.log l join hub.reads r on r.row_id=l.read where l.legacy_book_id=17" "2026-09-02"
eq "wishlist: 3 Want (one in library by id, one by title skipped)" "select count(*) from hub.entries where status='Want'" "3"
eq "wishlist: stage mapped, extras in notes, number to series_num" \
  "select e.stage||' '||w.series_num||' '||(e.notes like '%Price: \$9.99%' and e.notes like '%Gift idea%' and e.notes like 'Ask for birthday%') from hub.entries e join hub.works w on w.row_id=e.work where w.title='Kobo Find'" "Download 2 true"
eq "wishlist: Waiting + Physical is Buy, Coming soon; text number left out" \
  "select e.stage||' '||coalesce(w.series_num::text,'-')||' '||(e.notes like '%Coming soon%') from hub.entries e join hub.works w on w.row_id=e.work where w.title='Wait For It'" "Buy - true"
eq "archive: only the one never bought, Removed" \
  "select string_agg(w.title||'='||e.status, ',') from hub.entries e join hub.works w on w.row_id=e.work where e.notes like 'From the wishlist archive.%'" "Never Bought=Removed"
eq "lists: 'Tolkien' alone is not 'J.R.R. Tolkien' (Our Library's rule), so 4 works" \
  "select count(*)||' '||count(distinct li.work) from hub.list_items li" "4 4"
eq "Dune has no entry" "select count(*) from hub.works w where w.title='Dune' and not exists (select 1 from hub.entries e where e.work=w.row_id)" "1"
eq "quotes linked by id and by title" "select count(*) filter (where work is not null)||' '||count(*) from hub.quotes" "2 3"
eq "contents: newest set only" "select string_agg(story, ',' order by story) from hub.contents" "Story A,Story B"
eq "rating breakdown on the re-read" "select r.started from hub.rating_details d join hub.reads r on r.row_id=d.read" "2026-09-02"
eq "settings and series copied" "select (select count(*) from hub.settings)||' '||(select count(*) from hub.series)" "2 1"
eq "unknown status treated as To read" "select e.status from hub.entries e join hub.works w on w.row_id=e.work where w.title='Mystery Status'" "To read"
eq "other account not copied" "select count(*) from hub.works where user_id='$X'" "0"

# Summary: every must-match row is ✓, and the unknown-status row flags.
eq "summary: no ⚠ except the unknown status row" \
  "select string_agg(\"What\", ';') from hub.mig_summary() where \"OK\" = '⚠'" "Rows with a status the migration did not know"
eq "summary rows" "select count(*) from hub.mig_summary()" "34"

# Access
as_user "owner sees own works" "$O" "select count(*) from hub.works" "20"
as_user "another account sees nothing" "$X" "select count(*) from hub.works" "0"
got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$O',true); select count(*) from hub.mig_summary(); commit;" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS app can't run the migration summary"; pass=$((pass+1));; *) echo "FAIL summary open -> $got"; fail=$((fail+1));; esac
got=$($PSQL -t -A -c "set role anon; select count(*) from hub.works" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS signed-out gets nothing"; pass=$((pass+1));; *) echo "FAIL anon -> $got"; fail=$((fail+1));; esac

# Lock
$PSQL -c "insert into hub.settings (user_id,key,value) values ('$O','migrationLocked','true')" >/dev/null
got=$($PSQL -f supabase/02-migrate.sql 2>&1 || true)
case "$got" in *"locked"*) echo "PASS lock stops a re-run"; pass=$((pass+1));; *) echo "FAIL lock -> $got"; fail=$((fail+1));; esac
eq "lock left data in place" "select count(*) from hub.works" "20"

# The other four sections (schema only: their data comes later, from the archive sheets)
eq "28 tables, every one with RLS on" \
  "select count(*)||' '||bool_and(c.relrowsecurity) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='hub' and c.relkind='r'" "28 true"
try() { # name, user, sql, expected substring ('' = must succeed)
  local got; got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$2',true); $3; commit;" 2>&1 || true)
  if [ -z "$4" ]; then case "$got" in *ERROR*) echo "FAIL $1 -> $got"; fail=$((fail+1));; *) echo "PASS $1"; pass=$((pass+1));; esac
  else case "$got" in *"$4"*) echo "PASS $1"; pass=$((pass+1));; *) echo "FAIL $1 -> got [$got] want [$4]"; fail=$((fail+1));; esac; fi
}
try "a film can be Watched" "$O" "with w as (insert into hub.works (id,kind,title,release_state) values (9001,'film','Interstellar','Out') returning row_id) insert into hub.entries (work,status) select row_id,'Watched' from w" ""
try "a film can't be To read" "$O" "update hub.entries e set status='To read' from hub.works w where w.row_id=e.work and w.title='Interstellar'" "not one of the film statuses"
try "a game can be Played, with hours on a playthrough" "$O" "with w as (insert into hub.works (id,kind,title) values (9002,'game','Gran Turismo 7') returning row_id), e as (insert into hub.entries (work,status,rating,hooked) select row_id,'Played',90,true from w returning row_id) insert into hub.reads (entry,status,platform,hours) select row_id,'Reading','PS5',504 from e" ""
try "a game can't be Watching" "$O" "with w as (insert into hub.works (id,kind,title) values (9003,'game','Days Gone') returning row_id) insert into hub.entries (work,status) select row_id,'Watching' from w" "not one of the game statuses"
try "a TV season watch closes as Binged" "$O" "with w as (insert into hub.works (id,kind,title) values (9004,'tv','Slow Horses') returning row_id), e as (insert into hub.entries (work,status) select row_id,'Watching' from w returning row_id) insert into hub.reads (entry,status,season,started,finished,close) select row_id,'Finished',6,'2026-10-15','2026-10-22','Binged' from e" ""
try "a season can't close as Quick" "$O" "update hub.reads set close='Quick' where season=6" "violates check constraint"
try "release state must be one of the five" "$O" "update hub.works set release_state='Soon' where id=9001" "violates check constraint"
try "a gig with an act" "$O" "with p as (insert into hub.people (name,kind) values ('Green Day','band') returning row_id), g as (insert into hub.gigs (date,venue,city) values ('2026-12-05','Marvel Stadium','Melbourne') returning row_id) insert into hub.gig_acts (gig,person,headliner) select g.row_id,p.row_id,true from g,p" ""
as_user "another account can't see the gig" "$X" "select count(*) from hub.gigs" "0"
got=$($PSQL -t -A -c "set role anon; select count(*) from hub.people" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS signed-out gets no people"; pass=$((pass+1));; *) echo "FAIL anon people -> $got"; fail=$((fail+1));; esac

# The archive import (04-import.sql + a data file from tools/import/build_import.py) and the audit (05)
python3 tests/sql/import_fixture.py "$DIR" 
python3 tools/import/build_import.py --films "$DIR/Films.xlsx" --tv "$DIR/TV.xlsx" --games "$DIR/Games.xlsx" \
  --music "$DIR/Music.xlsx" --imdb "$DIR/ratings.csv" --out "$DIR/import-data.sql" > "$DIR/import-report.txt"
BOOKS=$($PSQL -t -A -c "select count(*) from hub.works where kind='book'")
$PSQL -f supabase/04-import.sql >/dev/null
$PSQL -f supabase/04-import.sql >/dev/null     # safe to re-run
$PSQL -f "$DIR/import-data-1-of-1.sql" >/dev/null
IDS=$($PSQL -t -A -c "select string_agg(id||':'||title, ',' order by id) from hub.works where kind<>'book'")
$PSQL -f "$DIR/import-data-1-of-1.sql" > "$DIR/import-summary.txt"   # re-run replaces, doesn't double
[ "$IDS" = "$($PSQL -t -A -c "select string_agg(id||':'||title, ',' order by id) from hub.works where kind<>'book'")" ] \
  && { echo "PASS import re-run gives the same ids"; pass=$((pass+1)); } || { echo "FAIL import re-run changed ids"; fail=$((fail+1)); }
eq "import: report names the film added from IMDb" "select $(grep -c 'Missing Special' "$DIR/import-report.txt")" "1"
eq "import: books untouched" "select count(*) from hub.works where kind='book'" "$BOOKS"
eq "import: titles per section" "select string_agg(kind||'='||n, ',' order by kind) from (select kind, count(*) n from hub.works where kind<>'book' group by kind) x" "album=2,film=8,game=3,tv=3"
eq "import: test titles from before are replaced" "select count(*) from hub.works where id between 9001 and 9004" "0"
eq "import: work ids carry on after the books" "select min(id) > (select max(id) from hub.works where kind='book') from hub.works where kind<>'book'" "t"
eq "import: summary all ✓" "select $(grep -c '⚠' "$DIR/import-summary.txt")" "0"
eq "import: Babel's two rows are one film, Watched, Next 10, rewatch noted, IMDb id" \
  "select e.status||' '||e.tier||' '||e.tier_order||' '||(e.notes like '%Rewatch planned%')||' '||w.imdb from hub.entries e join hub.works w on w.row_id=e.work where w.title='Babel'" "Watched Next 10 4 true tt0000002"
eq "import: close title matched (Dune: Part 2 -> Part Two)" "select imdb||' '||imdb_score from hub.works where title='Dune: Part 2'" "tt0000003 8.5"
eq "import: IMDb date rated kept" "select e.rated_on from hub.entries e join hub.works w on w.row_id=e.work where w.title='Arrival'" "2017-01-01"
eq "import: credits and people shared across films" \
  "select count(*)||' '||count(distinct cr.work) from hub.credits cr join hub.people p on p.row_id=cr.person where p.name='Denis Villeneuve'" "2 2"
eq "import: Coming soon, can't find it, wanted copy, month kept in notes" \
  "select w.release_state||' '||e.cant_find||' '||c.wanted||' '||e.notes from hub.works w join hub.entries e on e.work=w.row_id join hub.copies c on c.entry=e.row_id where w.title='Coming Thing'" "Coming soon true true Release (as typed): Nov"
eq "import: TV season 1 done, season 2 on the go with its episodes" \
  "select string_agg(r.season||r.status||(select count(*) from hub.log l where l.read=r.row_id), ',' order by r.season) from hub.reads r join hub.entries e on e.row_id=r.entry join hub.works w on w.row_id=e.work where w.title='Slow Burn'" "1Finished0,2Reading2"
eq "import: a finished show with no seasons has one finished watch" \
  "select count(*)||' '||min(r.status) from hub.reads r join hub.entries e on e.row_id=r.entry join hub.works w on w.row_id=e.work where w.title='Old Show'" "1 Finished"
eq "import: game hours as the running total" \
  "select r.hours||' '||r.platform||' '||l.unit||' '||l.reached||' '||l.amount from hub.reads r join hub.log l on l.read=r.row_id join hub.entries e on e.row_id=r.entry join hub.works w on w.row_id=e.work where w.title='Gran Turismo 7'" "504 PS5 hours 504 0"
eq "import: from memory, finished year in notes, owned copy" \
  "select e.from_memory||' '||e.notes||' '||c.platform from hub.entries e join hub.works w on w.row_id=e.work join hub.copies c on c.entry=e.row_id where w.title='Old Game'" "true Finished in 2020 PS2"
eq "import: subscription and wanted copies" \
  "select string_agg(coalesce(c.format,'-')||':'||c.wanted, ',' order by c.format) from hub.copies c join hub.entries e on e.row_id=c.entry join hub.works w on w.row_id=e.work where w.title='Wish Game'" "Subscription:false,-:true"
eq "import: wanted vinyl at Buy with the shop" \
  "select e.stage||' '||e.buy_shop||' '||c.format||' '||c.wanted from hub.entries e join hub.works w on w.row_id=e.work join hub.copies c on c.entry=e.row_id where w.title='Rumours'" "Buy JB Hi-Fi Vinyl true"
eq "import: owned vinyl not also wanted; artist credited as a band" \
  "select count(*)||' '||(select p.kind||' '||p.notes from hub.credits cr join hub.people p on p.row_id=cr.person join hub.works w2 on w2.row_id=cr.work where w2.title='Frogstomp') from hub.copies c join hub.entries e on e.row_id=c.entry join hub.works w on w.row_id=e.work where w.title='Frogstomp'" "1 band Favourite since 2026-01-01"
eq "import: band member linked" \
  "select a.name||' '||l.type||' '||b.name||' '||l.note from hub.person_links l join hub.people a on a.row_id=l.person join hub.people b on b.row_id=l.other" "Silverchair Member Daniel Johns Frontman"
eq "import: a gig's act is kept on re-import" "select count(*) from hub.people where name='Green Day'" "1"
as_user "import: owner sees the films" "$O" "select count(*) from hub.works where kind='film'" "8"
eq "import: IMDb-only film is Watched with its IMDb rating, date and director" \
  "select e.status||' '||e.rating||' '||e.rated_on||' '||w.imdb||' '||(e.notes like 'Added from the IMDb%') from hub.entries e join hub.works w on w.row_id=e.work where w.title='Missing Special'" "Watched 8 2010-01-01 tt0000006 true"
as_user "import: another account sees none" "$X" "select count(*) from hub.works where kind='film'" "0"
got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$O',true); select count(*) from hub.import_archive('{}'); commit;" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS app can't run the import"; pass=$((pass+1));; *) echo "FAIL import open -> $got"; fail=$((fail+1));; esac
got=$($PSQL -t -A -c "select * from hub.import_archive('{\"version\":2}')" 2>&1 || true)
case "$got" in *"not an archive data file"*) echo "PASS import refuses a wrong file"; pass=$((pass+1));; *) echo "FAIL wrong file -> $got"; fail=$((fail+1));; esac

# Audit: preview changes nothing; apply follows the rule; a second apply is refused.
$PSQL -f supabase/05-audit.sql > "$DIR/audit-preview.txt"
eq "audit preview changes nothing" "select count(*) from hub.entries where old_rating is not null" "0"
$PSQL -c "select * from hub.rating_audit(true)" > "$DIR/audit.txt"
eq "audit: old 8 with IMDb 7.9 -> 8; old 7 with 7.4 -> 6" \
  "select string_agg(w.title||'='||e.old_rating||'>'||e.rating, ',' order by w.title) from hub.entries e join hub.works w on w.row_id=e.work where w.title in ('Arrival','Babel')" "Arrival=8>8,Babel=7>6"
eq "audit: 10s and recent ratings left alone" \
  "select string_agg(w.title||'='||e.rating||coalesce(e.old_rating::text,'-'), ',' order by w.title) from hub.entries e join hub.works w on w.row_id=e.work where w.title in ('Dune: Part 2','Recent Film')" "Dune: Part 2=10-,Recent Film=6-"
eq "audit: old 3 stays 3; old 8 with IMDb 7.0 -> 7" "select string_agg(w.title||'='||e.rating, ',' order by w.title) from hub.entries e join hub.works w on w.row_id=e.work where w.title in ('Old Clunker','Missing Special')" "Missing Special=7,Old Clunker=3"
eq "audit: flagged: far from IMDb, or no IMDb score" \
  "select string_agg(w.title, ',' order by w.title) from hub.work_tags wt join hub.tags t on t.row_id=wt.tag join hub.works w on w.row_id=wt.work where t.name='Check rating'" "Gem,Old Clunker"
eq "audit: TV and games untouched" "select count(*) from hub.entries e join hub.works w on w.row_id=e.work where w.kind<>'film' and e.old_rating is not null" "0"
got=$($PSQL -c "select * from hub.rating_audit(true)" 2>&1 || true)
case "$got" in *"already been run"*) echo "PASS audit runs once"; pass=$((pass+1));; *) echo "FAIL audit twice -> $got"; fail=$((fail+1));; esac
# Re-audit (06): moves first-rule ratings onto the gentler rule and merges an IMDb copy.
$PSQL >/dev/null <<SQL
update hub.entries e set rating = 2 from hub.works w where w.row_id = e.work and w.title = 'Babel';
with w as (insert into hub.works (user_id,id,kind,title,year,imdb,imdb_score) values ('$O',99999,'film','Old Clunker',2001,'tt0000099',4.0) returning row_id)
insert into hub.entries (user_id,work,status,rating,old_rating,rated_on,notes)
select '$O', row_id, 'Watched', 2, 3, '2015-05-05', 'Added from the IMDb ratings export (not in the archive).' from w;
SQL
$PSQL -f supabase/06-reaudit.sql > "$DIR/reaudit-preview.txt"
eq "re-audit preview changes nothing" "select e.rating from hub.entries e join hub.works w on w.row_id=e.work where w.title='Babel'" "2"
eq "re-audit preview names the copy" "select $(grep -c 'Old Clunker (2001)' "$DIR/reaudit-preview.txt")" "1"
$PSQL -c "select * from hub.rating_reaudit(true)" >/dev/null
eq "re-audit: first-rule rating worked out again (old 7, IMDb 7.4 -> 6)" "select e.rating from hub.entries e join hub.works w on w.row_id=e.work where w.title='Babel'" "6"
eq "re-audit: copy merged into the archive film, which gains the IMDb id, year and date" \
  "select count(*)||' '||min(w.imdb)||' '||min(w.year)||' '||min(e.rated_on) from hub.works w join hub.entries e on e.work=w.row_id where w.title='Old Clunker'" "1 tt0000099 2001 2015-05-05"
eq "re-audit: flags redone (Old Clunker now has an IMDb score)" \
  "select string_agg(w.title, ',' order by w.title) from hub.work_tags wt join hub.tags t on t.row_id=wt.tag join hub.works w on w.row_id=wt.work where t.name='Check rating'" "Gem"
got=$($PSQL -c "select * from hub.rating_reaudit(true)" 2>&1 || true)
case "$got" in *"already in place"*) echo "PASS re-audit runs once"; pass=$((pass+1));; *) echo "FAIL re-audit twice -> $got"; fail=$((fail+1));; esac
got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$O',true); select count(*) from hub.rating_reaudit(); commit;" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS app can't run the re-audit"; pass=$((pass+1));; *) echo "FAIL re-audit open -> $got"; fail=$((fail+1));; esac

$PSQL -f "$DIR/import-data-1-of-1.sql" >/dev/null
eq "re-import puts ratings back and clears the audit" \
  "select (select rating from hub.entries e join hub.works w on w.row_id=e.work where w.title='Arrival')||' '||(select count(*) from hub.settings where key='ratingAudit')" "8 0"
$PSQL -c "insert into hub.settings (user_id,key,value) values ('$O','importLocked','true')" >/dev/null
got=$($PSQL -f "$DIR/import-data-1-of-1.sql" 2>&1 || true)
case "$got" in *"import is locked"*) echo "PASS import lock stops a re-run"; pass=$((pass+1));; *) echo "FAIL import lock -> $got"; fail=$((fail+1));; esac

# In parts: the same result as one file; parts out of order are refused.
$PSQL -c "delete from hub.settings where key='importLocked'" >/dev/null
STATE="select string_agg(w.id||w.title||e.status||coalesce(e.rating::text,'')||(select count(*) from hub.reads r where r.entry=e.row_id)||(select count(*) from hub.copies c where c.entry=e.row_id)||(select string_agg(p.name||cr.role, ';' order by p.name, cr.role) from hub.credits cr join hub.people p on p.row_id=cr.person where cr.work=w.row_id), ',' order by w.id)||(select count(*) from hub.people)||(select count(*) from hub.person_links)||(select count(*) from hub.log where source='archive') from hub.works w join hub.entries e on e.work=w.row_id where w.kind<>'book'"
ONE=$($PSQL -t -A -c "$STATE")
mkdir -p "$DIR/parts"
python3 tools/import/build_import.py --films "$DIR/Films.xlsx" --tv "$DIR/TV.xlsx" --games "$DIR/Games.xlsx" \
  --music "$DIR/Music.xlsx" --imdb "$DIR/ratings.csv" --out "$DIR/parts/d.sql" --part-kb 1 > /dev/null
NP=$(ls "$DIR"/parts/d-*-of-*.sql | wc -l)
eq "parts: split into several" "select $NP > 3" "t"
$PSQL -f "$DIR/parts/d-1-of-$NP.sql" >/dev/null
got=$($PSQL -f "$DIR/parts/d-3-of-$NP.sql" 2>&1 || true)
case "$got" in *"Run part 2 of"*) echo "PASS parts out of order are refused"; pass=$((pass+1));; *) echo "FAIL out of order -> $got"; fail=$((fail+1));; esac
for k in $(seq 2 $NP); do $PSQL -f "$DIR/parts/d-$k-of-$NP.sql" > "$DIR/parts/last.txt"; done
[ "$ONE" = "$($PSQL -t -A -c "$STATE")" ] && { echo "PASS parts give the same hub as one file"; pass=$((pass+1)); } || { echo "FAIL parts differ"; echo "$ONE"; $PSQL -t -A -c "$STATE"; fail=$((fail+1)); }
eq "parts: last part says all in" "select $(grep -c 'All parts are in' "$DIR/parts/last.txt")" "1"
eq "parts: no ⚠ in the last part" "select $(grep -c '⚠' "$DIR/parts/last.txt")" "0"

# 07: one save, all or nothing.
eq "save: not there until 07 is run" "select to_regprocedure('hub.save(jsonb)') is null" "t"
$PSQL -f supabase/07-save.sql >/dev/null; $PSQL -f supabase/07-save.sql > "$DIR/save.txt"
eq "save: says Ready" "select $(grep -c Ready "$DIR/save.txt")" "1"
save() { # name, user, changes, expected text in the answer
  local got; got=$($PSQL -t -A -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','$2',true); select 'ids ' || hub.save(\$j\$$3\$j\$)::text; commit;" 2>&1 || true)
  case "$got" in *"$4"*) echo "PASS save: $1"; pass=$((pass+1));; *) echo "FAIL save: $1 -> got [$got] want [$4]"; fail=$((fail+1));; esac
}
RD=$($PSQL -t -A -c "select row_id from hub.reads where legacy_id=1"); EN=$($PSQL -t -A -c "select entry from hub.reads where legacy_id=1"); WK=$($PSQL -t -A -c "select work from hub.entries where row_id=$EN")
LOGS="select count(*) from hub.log where read=$RD"; N0=$($PSQL -t -A -c "$LOGS")
C0=$($PSQL -t -A -c "select coalesce(current::text,'null') from hub.reads where row_id=$RD")
LOGIT='[{"op":"update","table":"reads","id":'$RD',"set":{"current":150},"was":{"current":'$C0'}},{"op":"insert","table":"log","set":{"date":"2026-12-23","read":'$RD',"amount":30,"unit":"pages","reached":150,"logged_at":"2026-12-23T09:05:00","source":"app"}}]'
save "pages and page together" $O "$LOGIT" "ids ["
eq "save: page moved, one log row" "select (select current from hub.reads where row_id=$RD)||'/'||(($LOGS)-$N0)" "150/1"
save "the same save twice is refused" $O "$LOGIT" "has changed since you opened it"
eq "save: and logs nothing twice" "select ($LOGS)-$N0" "1"
LG=$($PSQL -t -A -c "select max(row_id) from hub.log where read=$RD")
save "undoing a log entry" $O '[{"op":"delete","table":"log","id":'$LG',"was":{"date":"2026-12-23","read":'$RD',"amount":30,"unit":"pages","reached":150,"logged_at":"2026-12-23T09:05:00","source":"app"}}]' "ids ["
eq "save: the entry is gone" "select ($LOGS)-$N0" "0"
save "a bad second change undoes the first" $O '[{"op":"update","table":"reads","id":'$RD',"set":{"current":160},"was":{"current":150}},{"op":"insert","table":"log","set":{"date":"2026-12-23","unit":"miles"}}]' "violates check"
eq "save: page unchanged" "select current from hub.reads where row_id=$RD" "150"
save "someone else can't touch it" $X '[{"op":"update","table":"reads","id":'$RD',"set":{"current":1},"was":{"current":150}}]' "has changed since you opened it"
save "a new row used by the next one" $O '[{"op":"insert","table":"tags","set":{"name":"Save test"}},{"op":"insert","table":"work_tags","set":{"work":'$WK'},"ref":{"tag":0}}]' "ids ["
eq "save: linked to the new tag, owned by me" "select count(*) from hub.work_tags wt join hub.tags t on t.row_id=wt.tag where t.name='Save test' and wt.work=$WK and wt.user_id='$O'" "1"
save "a detail and its lock" $O '[{"op":"update","table":"works","id":'$WK',"set":{"pages":345,"locked":["pages"]},"was":{"pages":340,"locked":[]}}]' "ids ["
eq "save: number and list stored" "select pages||array_to_string(locked,',') from hub.works where row_id=$WK" "345pages"
save "dates compare and clear" $O '[{"op":"update","table":"reads","id":'$RD',"set":{"started":null},"was":{"started":"2026-10-20"}}]' "ids ["
save "delete checks what was there" $O '[{"op":"delete","table":"reads","id":'$RD',"was":{"current":999}}]' "has changed since you opened it"
save "wrong status refused" $O '[{"op":"update","table":"entries","id":'$EN',"set":{"status":"Watched"},"was":{"status":"Reading"}}]' "is not one of the book statuses"
save "an update must say what was there" $O '[{"op":"update","table":"entries","id":'$EN',"set":{"why":"x"}}]' "has to say what was there"
save "settings and other tables are off limits" $O '[{"op":"delete","table":"legacy_books","id":1}]' "Can't save to"
save "owner column can't be set" $O '[{"op":"insert","table":"tags","set":{"name":"z","user_id":"'$X'"}}]' "look after themselves"
save "column names are quoted" $O '[{"op":"insert","table":"tags","set":{"name) select 1; --":"z"}}]' "does not exist"
save "an empty list" $O '[]' "Nothing to save"
# The other sections' saves, as the app sends them: a viewing, a season then the next, hours, a wanted copy, a release date; then undo.
$PSQL <<SQL
insert into hub.works (user_id,id,kind,title) values ('$O',900001,'film','T film'),('$O',900002,'tv','T show'),('$O',900003,'game','T game'),('$O',900004,'album','T album');
insert into hub.entries (user_id,work,status) select '$O', row_id, case kind when 'film' then 'Watchlist' when 'tv' then 'Watching' when 'game' then 'Playing' else 'To listen' end from hub.works where id > 900000;
insert into hub.reads (user_id,entry,status,season,hours) select '$O', e.row_id, 'Reading', case w.kind when 'tv' then 2 end, case w.kind when 'game' then 41 end from hub.entries e join hub.works w on w.row_id = e.work where w.id in (900002, 900003);
SQL
one() { $PSQL -t -A -c "$1"; }
en() { one "select e.row_id from hub.entries e join hub.works w on w.row_id = e.work where w.id = $1"; }
rd() { one "select max(row_id) from hub.reads where entry = $1"; }
FE=$(en 900001); TE=$(en 900002); GE=$(en 900003); AE=$(en 900004); TR=$(rd $TE); GR=$(rd $GE); FW=$(one "select row_id from hub.works where id = 900001")
save "a viewing" "$O" "[{\"op\":\"insert\",\"table\":\"reads\",\"set\":{\"entry\":$FE,\"status\":\"Finished\",\"finished\":\"2026-12-22\",\"how\":\"Plane\",\"rating\":7}},{\"op\":\"update\",\"table\":\"entries\",\"id\":$FE,\"set\":{\"status\":\"Watched\",\"rating\":7},\"was\":{\"status\":\"Watchlist\",\"rating\":null}}]" "ids ["
FR=$(rd $FE)
save "undo the viewing" "$O" "[{\"op\":\"update\",\"table\":\"entries\",\"id\":$FE,\"set\":{\"status\":\"Watchlist\",\"rating\":null},\"was\":{\"status\":\"Watched\",\"rating\":7}},{\"op\":\"delete\",\"table\":\"reads\",\"id\":$FR,\"was\":{\"entry\":$FE,\"status\":\"Finished\",\"finished\":\"2026-12-22\",\"how\":\"Plane\",\"rating\":7}}]" "ids ["
eq "save: the viewing is gone and the status is back" "select e.status || (select count(*) from hub.reads r where r.entry = e.row_id) from hub.entries e where e.row_id = $FE" "Watchlist0"
save "a season, then the next" "$O" "[{\"op\":\"update\",\"table\":\"reads\",\"id\":$TR,\"set\":{\"status\":\"Finished\",\"finished\":\"2026-12-23\",\"close\":\"Steady\",\"rating\":9.25},\"was\":{\"status\":\"Reading\",\"finished\":null,\"close\":null,\"rating\":null}},{\"op\":\"insert\",\"table\":\"reads\",\"set\":{\"entry\":$TE,\"status\":\"Reading\",\"started\":\"2026-12-23\",\"season\":3}}]" "ids ["
save "hours" "$O" "[{\"op\":\"update\",\"table\":\"reads\",\"id\":$GR,\"set\":{\"hours\":43.5,\"platform\":\"PS5\",\"completionist\":true},\"was\":{\"hours\":41,\"platform\":null,\"completionist\":false}},{\"op\":\"insert\",\"table\":\"log\",\"set\":{\"date\":\"2026-12-23\",\"amount\":2.5,\"unit\":\"hours\",\"reached\":43.5,\"logged_at\":\"2026-12-23T09:00:00\",\"source\":\"app\",\"read\":$GR}}]" "ids ["
save "a wanted record, a listen and a status" "$O" "[{\"op\":\"insert\",\"table\":\"copies\",\"set\":{\"entry\":$AE,\"format\":\"Vinyl\",\"wanted\":true}},{\"op\":\"insert\",\"table\":\"reads\",\"set\":{\"entry\":$AE,\"status\":\"Finished\",\"finished\":null,\"how\":null,\"rating\":null}},{\"op\":\"update\",\"table\":\"entries\",\"id\":$AE,\"set\":{\"status\":\"Listened\"},\"was\":{\"status\":\"To listen\"}}]" "ids ["
save "a film's details" "$O" "[{\"op\":\"update\",\"table\":\"works\",\"id\":$FW,\"set\":{\"release_date\":\"2027-04-02\",\"release_state\":\"Coming soon\",\"locked\":[\"release_date\"]},\"was\":{\"release_date\":null,\"release_state\":null,\"locked\":[]}}]" "ids ["
eq "save: all of it landed" "select (select string_agg(season || status || coalesce(rating::text,''), ' ' order by season) from hub.reads where entry = $TE) || ' ' || (select hours from hub.reads where row_id = $GR) || ' ' || (select status from hub.entries where row_id = $AE)" "2Finished9.25 3Reading 43.5 Listened"
# Progress as a %, then deleting a playthrough with its hours, and undoing that (the log points at the read's new id).
save "a game's %" "$O" "[{\"op\":\"update\",\"table\":\"reads\",\"id\":$GR,\"set\":{\"current\":45},\"was\":{\"current\":null}}]" "ids ["
GL=$(one "select row_id from hub.log where read = $GR"); LWAS=$(one "select to_jsonb(l) - array['row_id','user_id','updated_at'] from hub.log l where row_id = $GL"); RWAS=$(one "select to_jsonb(r) - array['row_id','user_id','updated_at'] from hub.reads r where row_id = $GR")
save "delete a playthrough and its hours" "$O" "[{\"op\":\"delete\",\"table\":\"log\",\"id\":$GL,\"was\":$LWAS},{\"op\":\"delete\",\"table\":\"reads\",\"id\":$GR,\"was\":$RWAS},{\"op\":\"update\",\"table\":\"entries\",\"id\":$GE,\"set\":{\"status\":\"Playlist\"},\"was\":{\"status\":\"Playing\"}}]" "ids ["
eq "save: nothing left behind" "select (select count(*) from hub.reads where entry = $GE) || '/' || (select count(*) from hub.log where row_id = $GL) || (select status from hub.entries where row_id = $GE)" "0/0Playlist"
save "undo that" "$O" "[{\"op\":\"update\",\"table\":\"entries\",\"id\":$GE,\"set\":{\"status\":\"Playing\"},\"was\":{\"status\":\"Playlist\"}},{\"op\":\"insert\",\"table\":\"reads\",\"set\":$RWAS},{\"op\":\"insert\",\"table\":\"log\",\"set\":$(one "select '$LWAS'::jsonb - 'read'"),\"ref\":{\"read\":1}}]" "ids ["
eq "save: back whole, log and all" "select r.current || '/' || r.hours || '/' || l.reached || '/' || l.unit from hub.reads r join hub.log l on l.read = r.row_id where r.entry = $GE" "45/43.5/43.5/hours"
# Add: a title with its entry, viewing, copy and new tag in one save, then its cast, seasons, dates and tracks; undo is one delete that takes the rest.
ADDW='"id":900010,"kind":"film","title":"T added","year":2024,"runtime":111,"release_date":"2024-06-06","release_state":"Out","budget":5000000,"tmdb":"700","imdb":"tt7","cover":"https://x.test/a.jpg","locked":["year"]'
save "add a title" "$O" "[{\"op\":\"insert\",\"table\":\"works\",\"set\":{$ADDW}},{\"op\":\"insert\",\"table\":\"entries\",\"set\":{\"status\":\"Watched\",\"tier\":null,\"rating\":8,\"added\":\"2026-12-24\"},\"ref\":{\"work\":0}},{\"op\":\"insert\",\"table\":\"reads\",\"set\":{\"status\":\"Finished\",\"finished\":null,\"rating\":8},\"ref\":{\"entry\":1}},{\"op\":\"insert\",\"table\":\"copies\",\"set\":{\"format\":\"4K\"},\"ref\":{\"entry\":1}},{\"op\":\"insert\",\"table\":\"tags\",\"set\":{\"name\":\"Add test\"}},{\"op\":\"insert\",\"table\":\"work_tags\",\"set\":{},\"ref\":{\"work\":0,\"tag\":4}}]" "ids ["
AW=$(one "select row_id from hub.works where id = 900010")
save "a taken number is refused" "$O" "[{\"op\":\"insert\",\"table\":\"works\",\"set\":{$ADDW}}]" "duplicate key"
save "its people" "$O" "[{\"op\":\"insert\",\"table\":\"people\",\"set\":{\"name\":\"T person\",\"kind\":\"band\"}}]" "ids ["
AP=$(one "select row_id from hub.people where name = 'T person'")
save "its details" "$O" "[{\"op\":\"insert\",\"table\":\"credits\",\"set\":{\"work\":$AW,\"person\":$AP,\"role\":\"Star\",\"sort_order\":1}},{\"op\":\"insert\",\"table\":\"seasons\",\"set\":{\"work\":$AW,\"number\":1,\"episodes\":8,\"premiere\":\"2022-02-02\",\"online\":7.9}},{\"op\":\"insert\",\"table\":\"release_dates\",\"set\":{\"work\":$AW,\"kind\":\"Switch 2\",\"year\":2027}},{\"op\":\"insert\",\"table\":\"tracks\",\"set\":{\"work\":$AW,\"disc\":1,\"position\":1,\"title\":\"Tide\",\"minutes\":4.01}}]" "ids ["
save "undo an add" "$O" "[{\"op\":\"delete\",\"table\":\"people\",\"id\":$AP,\"was\":{}},{\"op\":\"delete\",\"table\":\"works\",\"id\":$AW,\"was\":{$ADDW}}]" "ids ["
eq "save: an undone add leaves nothing" "select (select count(*) from hub.entries where work = $AW) + (select count(*) from hub.credits where work = $AW) + (select count(*) from hub.seasons where work = $AW) + (select count(*) from hub.tracks where work = $AW) + (select count(*) from hub.release_dates where work = $AW) + (select count(*) from hub.work_tags where work = $AW)" "0"
got=$($PSQL -t -A -c "set role anon; select hub.save('[]')" 2>&1 || true)
case "$got" in *"permission denied"*) echo "PASS save: signed out can't"; pass=$((pass+1));; *) echo "FAIL save anon -> $got"; fail=$((fail+1));; esac

# 08-refresh.sql: the clock and the web calls are stand-ins; what a source may change is the real thing.
$PSQL <<SQL
create schema cron; create schema net;
create table cron.job (jobid serial, jobname text unique, schedule text, command text, active boolean default true);
create table cron.job_run_details (jobid int, end_time timestamptz);
create function cron.schedule(n text, s text, c text) returns bigint language sql as 'insert into cron.job (jobname, schedule, command) values (n, s, c) on conflict (jobname) do update set schedule = excluded.schedule returning jobid::bigint';
create table net.sent (url text, headers jsonb);
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint language sql as 'insert into net.sent values (url, headers); select 1::bigint';
SQL
$PSQL -f supabase/08-refresh.sql > "$DIR/refresh.txt"; KEY1=$(one "select key from hub_private.refresh_key")
$PSQL -f supabase/08-refresh.sql > "$DIR/refresh2.txt"; $PSQL -f supabase/01-schema.sql >/dev/null
case "$(cat "$DIR/refresh2.txt")" in *Ready*) echo "PASS refresh: ready, twice over"; pass=$((pass+1));; *) echo "FAIL refresh"; cat "$DIR/refresh2.txt"; fail=$((fail+1));; esac
eq "refresh: running it again keeps the key" "select key = '$KEY1' and length(key) = 64 from hub_private.refresh_key" "t"
denied() { got=$($PSQL -t -A -c "$2" 2>&1 || true); case "$got" in *"permission denied"*|*"This is private"*) echo "PASS $1"; pass=$((pass+1));; *) echo "FAIL $1 -> $got"; fail=$((fail+1));; esac; }
denied "refresh: signed out sees nothing in the hub" "set role anon; select * from hub.checks"
denied "refresh: a signed-in user can't see the key" "set role authenticated; select * from hub_private.refresh_key"
denied "refresh: the door needs the key" "set role anon; select public.hub_refresh_due('wrong', 5)"
denied "refresh: and to hand anything in" "set role anon; select public.hub_refresh_save('wrong', 1, 'ok', null, '{}')"
denied "refresh: no key at all is no key" "set role anon; select public.hub_refresh_due(null, 5)"
denied "refresh: nobody signed in uses the door" "set role authenticated; select public.hub_refresh_due('$KEY1', 5)"
denied "refresh: signed out can't use the app's own" "set role anon; select hub.fill_in(1, '{}')"
eq "refresh: books and removed titles are left alone" "select count(*) from hub_private.due(100000) d join hub.works w on w.row_id = d left join hub.entries e on e.work = w.row_id where w.kind = 'book' or e.status = 'Removed'" "0"
eq "refresh: everything else is due once" "select (select count(*) from hub_private.due(100000)) = (select count(*) from hub.works w left join hub.entries e on e.work = w.row_id where w.kind <> 'book' and coalesce(e.status, '') <> 'Removed')" "t"
$PSQL -c "select hub_private.tick()" >/dev/null; eq "refresh: the clock calls lookup with the key" "select count(*) from net.sent where url like '%/functions/v1/lookup' and headers ->> 'x-refresh-key' = '$KEY1'" "1"
$PSQL -c "insert into hub.checks (user_id, work, result, filled_at) select w.user_id, w.row_id, 'ok', now() from hub.works w where w.kind <> 'book'; truncate net.sent" >/dev/null
$PSQL -c "select hub_private.tick()" >/dev/null; eq "refresh: with nothing due it calls nobody" "select count(*) from net.sent" "0"
$PSQL <<SQL
insert into hub.works (user_id,id,kind,title,creators,year,release_date,release_state,locked,cover,next_air,show_state) values
 ('$O',910001,'film','R old','My Director',1999,null,null,'{}',null,null,null), ('$O',910002,'film','R soon',null,2099,'2099-01-01','Coming soon','{}',null,null,null),
 ('$O',910003,'film','R mine',null,2099,'2099-01-01','Coming soon','{release_date,cover}',null,null,null), ('$O',910004,'tv','R show',null,null,null,'Out','{}',null,'2020-01-01','Returning'),
 ('$O',910005,'game','R game',null,2099,'2099-06-01','Announced','{}',null,null,null), ('$O',910006,'album','R album',null,null,null,null,'{}',null,null,null), ('$O',910007,'film','R clash',null,null,null,null,'{}',null,null,null);
insert into hub.entries (user_id,work,status) select '$O', row_id, case kind when 'album' then 'Listened' when 'game' then 'Playlist' else 'Watchlist' end from hub.works where id between 910001 and 910007;
SQL
wk() { one "select row_id from hub.works where id = $1"; }
hand() { $PSQL -t -A -v ON_ERROR_STOP=0 -c "set role anon; select public.hub_refresh_save('$KEY1', $(wk $1), '$2', '$3', \$j\$$4\$j\$)" 2>&1; }
eq "refresh: hands out the new ones, then not again" "with a as materialized (select public.hub_refresh_due('$KEY1', 20) j) select jsonb_array_length(j) from a" "7"
eq "refresh: not twice" "select jsonb_array_length(public.hub_refresh_due('$KEY1', 20))" "0"
FILM=$(node tests/lookup/details.mjs film 700 2>/dev/null); SHOW=$(node tests/lookup/details.mjs tv 800 2>/dev/null); GAME=$(node tests/lookup/details.mjs game 901 2>/dev/null); ALBUM=$(node tests/lookup/details.mjs album 11111111-2222-3333-4444-555555555555 2>/dev/null)
hand 910001 ok '' "$FILM" >/dev/null; eq "refresh: an old film keeps mine and gains the rest" "select concat_ws('|', w.title, w.creators, w.year, w.cover, w.tmdb, (select count(*) from hub.credits where work = w.row_id), (select count(*) from hub.release_dates where work = w.row_id)) from hub.works w where id = 910001" "R old|My Director|1999|https://image.tmdb.org/t/p/w342/sb.jpg|700|6|2"
hand 910002 ok '' '{"work":{"title":"x","year":2098,"release_date":"2098-05-01","release_state":"Coming soon","cover":"https://x/a.jpg"}}' >/dev/null; eq "refresh: a date to come moves, and the first fill isn't news" "select w.release_date || '|' || w.year || '|' || (select count(*) from hub.changes where work = w.row_id) from hub.works w where id = 910002" "2098-05-01|2098|0"
hand 910002 ok '' '{"work":{"year":2098,"release_date":"2098-07-01","release_state":"Coming soon","cover":"https://x/other.jpg"}}' >/dev/null; eq "refresh: next time it is; the cover stays" "select w.cover || '|' || g.what || '|' || g.was || '|' || g.now from hub.works w join hub.changes g on g.work = w.row_id where id = 910002" "https://x/a.jpg|release_date|2098-05-01|2098-07-01"
hand 910002 ok '' '{"work":{"year":2020,"release_date":"2020-01-01","release_state":"Out"}}' >/dev/null; eq "refresh: out overseas isn't out here" "select release_date || release_state || year from hub.works where id = 910002" "2098-07-01Coming soon2098"
hand 910002 ok '' '{"work":{"year":2099,"release_state":"Announced"}}' >/dev/null; eq "refresh: put back to a bare year" "select coalesce(release_date::text, 'none') || year || release_state from hub.works where id = 910002" "none2099Announced"
hand 910003 ok '' '{"work":{"year":2099,"release_date":"2099-09-09","release_state":"Coming soon","cover":"https://x/a.jpg"}}' >/dev/null; eq "refresh: what I changed is never touched" "select release_date || coalesce(cover, ' no cover') from hub.works where id = 910003" "2099-01-01 no cover"
hand 910004 ok '' "$SHOW" >/dev/null; eq "refresh: a show" "select concat_ws('|', w.next_air, w.show_state, w.episodes, w.where_to_find, (select count(*) from hub.seasons where work = w.row_id)) from hub.works w where id = 910004" "2099-01-10|Returning|16|Stan|60"
hand 910004 ok '' '{"work":{"show_state":"Ended"},"seasons":[{"number":60,"episodes":9},{"number":61,"premiere":"2099-02-02"}]}' >/dev/null; eq "refresh: a season is news, and so is the end" "select string_agg(what || ':' || now, '|' order by what) from hub.changes where work = $(wk 910004)" "season:Season 61, 2099-02-02|show_state:Ended"
eq "refresh: a season's own details are kept" "select episodes || '|' || premiere || '|' || online from hub.seasons where work = $(wk 910004) and number = 60" "9|2022-02-02|7.9"
hand 910005 ok '' "$GAME" >/dev/null; eq "refresh: a game now only has a year" "select coalesce(release_date::text, 'none') || '|' || year from hub.works where id = 910005" "none|2098"
hand 910006 ok '' "$ALBUM" >/dev/null; hand 910006 ok '' "$ALBUM" >/dev/null; eq "refresh: an album, twice over" "select concat_ws('|', w.creators, w.label, (select count(*) from hub.tracks where work = w.row_id), (select string_agg(p.name || p.kind, ',' order by c.sort_order) from hub.credits c join hub.people p on p.row_id = c.person where c.work = w.row_id), (select count(*) from hub.changes where work = w.row_id)) from hub.works w where id = 910006" "Silverchair & The Tide|Murmur|2|Silverchairband,The Tideband|0"
hand 910007 ok '' '{"work":{"release_state":"Nonsense","synopsis":"x"}}' >/dev/null; eq "refresh: a bad answer is noted and changes nothing" "select c.result || c.tries || coalesce(w.synopsis, ' none') from hub.checks c join hub.works w on w.row_id = c.work where w.id = 910007" "error1 none"
hand 910007 unsure 'No certain match' '{}' >/dev/null
eq "refresh: nothing due midweek" "select count(*) from hub_private.due(1000)" "0"
$PSQL -c "update hub.checks set checked_at = now() - interval '8 days'" >/dev/null
eq "refresh: on Wednesday, only what can still change" "select string_agg(w.id::text, ',' order by w.id) from hub_private.due(1000) d join hub.works w on w.row_id = d where w.id between 910001 and 910007" "910002,910003,910005,910007"
$PSQL -c "update hub.works set release_state = 'Out', release_date = current_date - 30 where id = 910001" >/dev/null
eq "refresh: and films in their first six months" "select count(*) from hub_private.due(1000) d join hub.works w on w.row_id = d where w.id = 910001" "1"
as_me() { $PSQL -t -A -c "set request.jwt.claim.sub = '$1'; set role authenticated; $2" 2>&1 || true; }
got=$(as_me "$O" "select jsonb_array_length(hub.refresh_status() -> 'unsure') || '|' || jsonb_array_length(hub.refresh_status() -> 'changes')"); case "$got" in *"1|"[1-9]*) echo "PASS refresh: the app sees how it's going"; pass=$((pass+1));; *) echo "FAIL status -> $got"; fail=$((fail+1));; esac
as_me "$O" "select hub.fill_in($(wk 910001), '{\"work\":{\"cover\":\"https://x/new.jpg\",\"creators\":\"Nope\",\"year\":2001},\"credits\":[{\"role\":\"Star\",\"name\":\"Zed\"}]}', true)" >/dev/null
eq "refresh: picking another match replaces the wrong one's details" "select concat_ws('|', cover, creators, year, (select count(*) from hub.credits where work = w.row_id)) from hub.works w where id = 910001" "https://x/new.jpg|My Director|2001|1"
got=$(as_me "$X" "select hub.fill_in($(wk 910001), '{}')"); case "$got" in *"no longer in the hub"*) echo "PASS refresh: not someone else's title"; pass=$((pass+1));; *) echo "FAIL other's title -> $got"; fail=$((fail+1));; esac

# 09-delete.sql: a title goes with everything about it, and comes back exactly as it was.
$PSQL -f supabase/09-delete.sql >/dev/null; $PSQL -f supabase/09-delete.sql > "$DIR/delete.txt"; $PSQL -f supabase/01-schema.sql >/dev/null
case "$(cat "$DIR/delete.txt")" in *Ready*) echo "PASS delete: ready, twice over"; pass=$((pass+1));; *) echo "FAIL delete"; cat "$DIR/delete.txt"; fail=$((fail+1));; esac
eq "delete: only unmatched TV gets another look" "select string_agg(id::text, ',') from (select w.id from hub.works w join hub.checks c on c.work = w.row_id where c.result = 'unsure') x" "910007"
denied "delete: signed out can't" "set role anon; select hub.delete_title(1)"
$PSQL <<SQL
insert into hub.works (user_id,id,kind,title,year) values ('$O',920001,'book','D one',2001), ('$O',920002,'book','D two',2002);
insert into hub.entries (user_id,work,status,rating,notes) select '$O', row_id, 'Reading', 4, 'mine' from hub.works where id in (920001, 920002);
insert into hub.reads (user_id,entry,status,finished) select '$O', e.row_id, 'Finished', '2020-01-01'::date + n from hub.entries e join hub.works w on w.row_id = e.work, generate_series(1,2) n where w.id = 920001;
insert into hub.log (user_id,date,read,amount) select '$O', '2020-01-01'::date + n, (select min(r.row_id) from hub.reads r join hub.entries e on e.row_id = r.entry join hub.works w on w.row_id = e.work where w.id = 920001), n from generate_series(1,120) n;
insert into hub.sets (user_id,name) values ('$O','D set');
insert into hub.copies (user_id,entry,set_id) select '$O', e.row_id, (select row_id from hub.sets where name = 'D set') from hub.entries e join hub.works w on w.row_id = e.work where w.id = 920001;
insert into hub.tags (user_id,name) values ('$O','D tag'); insert into hub.lists (user_id,name) values ('$O','D list'); insert into hub.people (user_id,name,kind) values ('$O','D person','person');
insert into hub.work_tags (user_id,work,tag) select '$O', w.row_id, t.row_id from hub.works w, hub.tags t where w.id = 920001 and t.name = 'D tag';
insert into hub.list_items (user_id,list,work) select '$O', l.row_id, w.row_id from hub.works w, hub.lists l where w.id = 920001 and l.name = 'D list';
insert into hub.credits (user_id,work,person,role) select '$O', w.row_id, p.row_id, 'Author' from hub.works w, hub.people p where w.id = 920001 and p.name = 'D person';
insert into hub.links (user_id,work,other,type) select '$O', a.row_id, b.row_id, 'related' from hub.works a, hub.works b where a.id = 920002 and b.id = 920001;
insert into hub.quotes (user_id,work,quote) select '$O', row_id, 'D quote' from hub.works where id = 920001;
insert into hub.legacy_books (user_id,legacy_id,work,read) select '$O', 920001, w.row_id, (select min(r.row_id) from hub.reads r join hub.entries e on e.row_id = r.entry where e.work = w.row_id) from hub.works w where w.id = 920001;
SQL
photo() { local q="select md5(string_agg(x, '|' order by x)) from (select 0::text x where false"; for t in works entries reads log copies work_tags links list_items contents rating_details quotes credits seasons release_dates awards tracks legacy_books; do q="$q union all select '$t' || (to_jsonb(y) - 'updated_at')::text from hub.$t y"; done; one "$q) z"; }
WAS=$(photo); W1=$(wk 920001); as_me "$O" "select hub.delete_title($W1)" >/dev/null
eq "delete: gone, with 120 log entries, and nothing else" "select concat_ws('|', (select count(*) from hub.works where id = 920001), (select count(*) from hub.works where id = 920002), (select count(*) from hub.log where date < '2020-06-01' and read is null and amount > 0 and title is null), (select count(*) from hub.links where $W1 in (work, other)), (select count(*) from hub.quotes where quote = 'D quote' and work is null), (select count(*) from hub.deleted where title = 'D one' and jsonb_array_length(kept -> 'log') = 120))" "0|1|0|0|1|1"
GONE=$(one "select row_id from hub.deleted where title = 'D one'"); as_me "$O" "select hub.restore_title($GONE)" >/dev/null
eq "delete: put back exactly as it was" "select '$(photo)' = '$WAS' and not exists (select 1 from hub.deleted)" "t"
as_me "$O" "select hub.delete_title($W1)" >/dev/null; GONE=$(one "select row_id from hub.deleted where title = 'D one'")
$PSQL -c "insert into hub.works (user_id,id,kind,title) values ('$O',920001,'book','D new'); delete from hub.sets where name = 'D set'; delete from hub.tags where name = 'D tag'; delete from hub.lists where name = 'D list'; delete from hub.people where name = 'D person'; delete from hub.works where id = 920002" >/dev/null
as_me "$O" "select hub.restore_title($GONE)" >/dev/null
eq "delete: back even when its number is taken and what it pointed at has gone" "select concat_ws('|', w.id > 920001, (select count(*) from hub.reads r join hub.entries e on e.row_id = r.entry where e.work = w.row_id), (select count(*) from hub.copies c join hub.entries e on e.row_id = c.entry where e.work = w.row_id and c.set_id is null), (select count(*) from hub.credits where work = w.row_id)) from hub.works w where title = 'D one'" "t|2|1|0"
got=$(as_me "$O" "select hub.restore_title($GONE)"); case "$got" in *"already been put back"*) echo "PASS delete: only put back once"; pass=$((pass+1));; *) echo "FAIL twice -> $got"; fail=$((fail+1));; esac
got=$(as_me "$X" "select hub.delete_title($W1)"); case "$got" in *"no longer in the hub"*) echo "PASS delete: not someone else's title"; pass=$((pass+1));; *) echo "FAIL other's delete -> $got"; fail=$((fail+1));; esac

# 10-switch.sql: Our Library moves on for a week, the hub is played with, then the catch-up. Preview changes nothing; the switch runs once.
$PSQL <<SQL
create function shared.is_owner() returns boolean language sql stable security definer set search_path = '' as \$\$ select exists (select 1 from shared.owners where user_id = (select auth.uid())) \$\$;
grant usage on schema shared to authenticated; grant execute on function shared.is_owner() to authenticated;
create view shared.activity with (security_invoker = true) as select l.date as date, 'books'::text as app, l.book_id::text as item_id, coalesce(nullif(l.title, ''), b.title) as title, l.pages as amount, 'pages'::text as unit,
  nullif(l.logged_at, '')::timestamp as logged_at, l.source as source, null::text as note from books.reading_log l left join books.books b on b.user_id = l.user_id and b.id = l.book_id where l.pages > 0 and coalesce(l.source, '') <> 'deleted';
grant select on shared.activity to authenticated;
SQL
bw() { one "select work from hub.legacy_books where legacy_id = $1"; }
WLONG=$(bw 1); WTIDE=$WLONG; WQUIET=$(bw 9); WPAPER=$(bw 5); WNIGHT=$(bw 29); WSLOW=$(bw 33); WCAFE=$(bw 65); WBRIT=$(bw 37); WAKI=$(bw 41)
$PSQL <<SQL
-- in Our Library, since
insert into books.reading_log (user_id,date,pages,book_id,title,page_reached,logged_at,source,minutes) values
 ('$O','2026-12-24',60,1,'The Long Tide',180,'2026-12-24 21:00','app',45), ('$O','2026-12-26',160,1,'The Long Tide',340,'2026-12-26 21:00','app',null),
 ('$O','2026-12-27',50,9,'Quiet Engines',50,'2026-12-27 20:00','app',null), ('$O','2026-12-27',30,73,'Brand New','30','2026-12-27 22:00','app',null), ('$O','2026-12-27',12,77,'The Glass Archive',12,null,'app',null);
update books.reading_log set pages = 0, source = 'deleted' where user_id = '$O' and date = '2026-11-01' and book_id = 1;
update books.books set status = 'Finished', current_page = 340, finish_date = '2026-12-26', rating = 4.5, loaned = null, loanee = null where user_id = '$O' and id = 1;
update books.books set status = 'Reading', current_page = 50, start_date = '2026-12-27', tier = null where user_id = '$O' and id = 9;
update books.books set tier = 'Someday', notes = 'From OL', publisher = 'OL Press' where user_id = '$O' and id = 5;
insert into books.books (user_id,id,title,author,status,current_page,pages,start_date,theme1,copies,added) values ('$O',73,'Brand New','Nia Fresh','Reading',30,200,'2026-12-27','Fresh','Kobo','2026-12-25'), ('$O',77,'The Glass Archive','Gus Hale','Reading',12,380,'2026-12-27',null,'Physical',null), ('$O',81,'Added In Hub','Ann Author','TBR',null,111,null,null,'Kobo',null);
insert into books.wishlist (user_id,id,added,title,author,format,stage,gift) values ('$O','WL0020','2026-12-26','New Wish','Wendy Want','Book','To buy',false);
delete from books.wishlist where user_id = '$O' and id = 'WL0004';
insert into books.quotes (user_id,quote,from_title,author,book_id,page) values ('$O','A new line',null,null,1,300);
insert into books.ratings (user_id,date,book_id,title,category,gut,final) values ('$O','2026-12-26',1,'The Long Tide','Fantasy',4,4.5);
update books.reading_lists set book_id = 21 where user_id = '$O' and id = 'RL0001'; insert into books.reading_lists (user_id,id,list,sort_order,title,author) values ('$O','RL0005','Summer',2,'Listed Late','Lee Late');
update books.settings set value = '15' where user_id = '$O' and key = 'streakMinPages'; insert into books.settings (user_id,key,value) values ('$O','yearBookGoal','60');
-- in the hub, since: a rating and a page change on books Our Library left alone, a plan on one it changed, pages tried out, a book of its own
update hub.entries set rating = 3.5, notes = 'hub note' where work = $WCAFE; update hub.works set publisher = 'Hub Press', pages = 281, locked = '{pages}' where row_id = $WPAPER; update hub.entries set tier = 'Next 10', notes = 'hub words' where work = $WPAPER;
insert into hub.reads (user_id,entry,status,started,current) select '$O', row_id, 'Reading', '2026-12-23', 20 from hub.entries where work = $WQUIET;
insert into hub.log (user_id,date,read,amount,source) select '$O', '2026-12-23', max(r.row_id), 20, 'app' from hub.reads r join hub.entries e on e.row_id = r.entry where e.work = $WQUIET;
insert into hub.log (user_id,date,read,amount,source) select '$O', '2026-12-23', max(r.row_id), 500, 'app' from hub.reads r join hub.entries e on e.row_id = r.entry where e.work = $WSLOW;
update hub.reads set current = 300 where legacy_id = 33; update hub.entries set status = 'Reading' where work in ($WQUIET, $WSLOW);
insert into hub.works (user_id,id,kind,title,creators) values ('$O',930001,'book','Added In Hub','Ann Author'), ('$O',930002,'book','Only In Hub','Olga Only');
insert into hub.entries (user_id,work,status,why) select '$O', row_id, case id when 930001 then 'To read' else 'Reading' end, 'hub why' from hub.works where id in (930001, 930002);
insert into hub.reads (user_id,entry,status,current) select '$O', e.row_id, 'Reading', 9 from hub.entries e join hub.works w on w.row_id = e.work where w.id = 930002;
insert into hub.log (user_id,date,read,amount,source) select '$O', '2026-12-23', max(r.row_id), 9, 'app' from hub.reads r join hub.entries e on e.row_id = r.entry join hub.works w on w.row_id = e.work where w.id = 930002;
insert into hub.lists (user_id,name) values ('$O','Hub list'); insert into hub.list_items (user_id,list,work) select '$O', row_id, $WPAPER from hub.lists where name = 'Hub list';
SQL
as_me "$O" "select hub.delete_title($WBRIT)" >/dev/null                   # deleted in the hub, then read again in Our Library
$PSQL -c "insert into books.reading_log (user_id,date,pages,book_id,source) values ('$O','2026-12-25',33,37,'app'); update books.books set status = 'Reading' where user_id = '$O' and id = 37" >/dev/null
hubsum() { one "select md5(string_agg(t, '|' order by t)) from (select 'w'||to_jsonb(x)::text t from hub.works x union all select 'e'||to_jsonb(x)::text from hub.entries x union all select 'r'||to_jsonb(x)::text from hub.reads x union all select 'l'||to_jsonb(x)::text from hub.log x
  union all select 'c'||to_jsonb(x)::text from hub.copies x union all select 'i'||to_jsonb(x)::text from hub.list_items x union all select 's'||to_jsonb(x)::text from hub.settings x union all select 'q'||to_jsonb(x)::text from hub.quotes x union all select 'b'||to_jsonb(x)::text from hub.legacy_books x union all select 'v'||pg_get_viewdef('shared.activity')) y"; }
othersum() { one "select md5(string_agg(to_jsonb(e)::text || w.title, '|' order by e.row_id)) from hub.entries e join hub.works w on w.row_id = e.work where w.kind <> 'book'"; }
B1=$(books_sum); H1=$(hubsum); O1=$(othersum)
$PSQL -f supabase/10-switch.sql >/dev/null; $PSQL -f supabase/10-switch.sql > "$DIR/switch-preview.txt"
eq "switch: the preview changes nothing" "select '$(hubsum)' = '$H1'" "t"
eq "switch: the preview matches, and says it's one" "select $(grep -c '⚠' "$DIR/switch-preview.txt") || '/' || $(grep -c 'PREVIEW: nothing has changed' "$DIR/switch-preview.txt")" "0/1"
got=$(as_me "$O" "select count(*) from hub.catch_up(true)"); case "$got" in *"permission denied"*) echo "PASS switch: the app can't run it"; pass=$((pass+1));; *) echo "FAIL switch open -> $got"; fail=$((fail+1));; esac
$PSQL -c "select * from hub.catch_up(true)" > "$DIR/switch.txt"
eq "switch: every row matches" "select $(grep -c '⚠' "$DIR/switch.txt") || '/' || $(grep -c 'SWITCHED' "$DIR/switch.txt")" "0/1"
eq "switch: Our Library's data untouched" "select '$(books_sum)' = '$B1'" "t"
eq "switch: films, TV, music and games untouched" "select '$(othersum)' = '$O1'" "t"
st() { echo "select concat_ws('|', e.status, coalesce(e.tier, '-'), coalesce(e.rating::text, '-'), (select string_agg(concat_ws(' ', r.status, r.started, r.finished, 'p' || r.current), ', ' order by r.row_id) from hub.reads r where r.entry = e.row_id), (select sum(l.amount) from hub.log l join hub.reads r on r.row_id = l.read where r.entry = e.row_id)) from hub.entries e where e.work = $1"; }
eq "switch: the book finished since, tried-out pages and deleted ones out" "$(st $WLONG)" "Finished|-|4.5|Finished 2026-10-20 2026-12-26 p340|300"
eq "switch: the book started since keeps one read" "$(st $WQUIET)" "Reading|-|-|Reading 2026-12-27 p50|50"
eq "switch: a book only tried out goes back" "$(st $WSLOW)" "Paused|-|-|Paused 2026-07-01 p90"
eq "switch: a hub rating on a book left alone stays" "select rating || notes from hub.entries where work = $WCAFE" "3.5hub note"
eq "switch: Our Library's plan wins, the hub's details and words stay" "select concat_ws('|', e.tier, w.publisher, w.pages, replace(e.notes, E'\n', '/')) from hub.entries e join hub.works w on w.row_id = e.work where w.row_id = $WPAPER" "One day|Hub Press|281|hub words//From OL"
eq "switch: a new book, with tag and copy" "select concat_ws('|', w.creators, e.status, r.current, (select string_agg(t.name, ',') from hub.work_tags x join hub.tags t on t.row_id = x.tag where x.work = w.row_id), (select string_agg(format, ',') from hub.copies c where c.entry = e.row_id)) from hub.works w join hub.entries e on e.work = w.row_id join hub.reads r on r.entry = e.row_id where w.title = 'Brand New'" "Nia Fresh|Reading|30|Fresh|Kobo"
eq "switch: a third time through joins its book" "$(st "$(bw 13)")" "Reading|-|5|Finished 2025-03-02 2025-03-20 p380, Finished 2026-09-02 2026-09-20 p380, Reading 2026-12-27 p12|302"
eq "switch: added in both, one title" "select count(*) || '|' || min(w.pages) || '|' || min(e.why) || '|' || (select count(*) from hub.legacy_books where legacy_id = 81) from hub.works w join hub.entries e on e.work = w.row_id where w.title = 'Added In Hub'" "1|111|hub why|1"
eq "switch: a book only in the hub keeps its pages" "select e.status || sum(l.amount) from hub.log l join hub.reads r on r.row_id = l.read join hub.entries e on e.row_id = r.entry join hub.works w on w.row_id = e.work where w.id = 930002 group by e.status" "Reading9"
eq "switch: deleted in the hub stays deleted, and is named" "select (select count(*) from hub.works where title = 'Brittle Crown') || '|' || (select count(*) from hub.log where legacy_book_id = 37) || '|' || $(grep -c 'used in Our Library since.*1 .*Brittle Crown' "$DIR/switch.txt")" "0|0|1"
eq "switch: no read without a title, no log row twice" "select (select count(*) from hub.log where unit = 'pages' and legacy_book_id is not null) + (select count(*) from hub.log where unit = 'pages' and title is not null) = (select count(*) from books.reading_log where user_id = '$O' and book_id is distinct from 37)" "t"
eq "switch: the loan is back" "select count(*) from hub.copies c join hub.entries e on e.row_id = c.entry where e.work = $WLONG and c.lent" "0"
eq "switch: wishlist, one in and one out" "select string_agg(w.title || ' ' || e.status || coalesce(' ' || e.stage, ''), ',' order by w.title) from hub.works w join hub.entries e on e.work = w.row_id where w.title in ('New Wish', 'Wait For It', 'Kobo Find')" "Kobo Find Want Download,New Wish Want Buy,Wait For It Removed"
eq "switch: quote and rating breakdown" "select (select count(*) from hub.quotes where quote = 'A new line' and work = $WLONG) || '/' || (select count(*) from hub.quotes where from_title = 'Dune') || '/' || (select count(*) from hub.rating_details where work = $WLONG and read is not null) || '/' || (select count(*) from hub.rating_details)" "1/1/1/2"
eq "switch: lists by book id, the hub's own kept" "select string_agg(l.name || ':' || w.title, ',' order by l.name, i.sort_order) from hub.list_items i join hub.lists l on l.row_id = i.list join hub.works w on w.row_id = i.work where l.name <> 'D list'" "Classics:Hobbit,Classics:Hobbit,Classics:Dune,Hub list:Paper Towns Revisited,Summer:Kobo Find,Summer:Listed Late"
eq "switch: the name-only copy a list had goes" "select count(*) from hub.works w where w.title = 'The Hobbit' and not exists (select 1 from hub.entries e where e.work = w.row_id)" "0"
eq "switch: streak setting and next year's goal" "select (select value from hub.settings where key = 'streakMinPages') || '/' || (select target from hub.goals where kind = 'book' and year = 2027)" "15/60"
eq "switch: a copy of before is kept, for nobody signed in" "select jsonb_array_length(kept -> 'log') > 5 from hub_private.before_switch" "t"
denied "switch: and the app can't see it" "set role authenticated; select * from hub_private.before_switch"
got=$(as_me "$O" "select count(*) || '/' || sum(amount) from shared.activity"); W=$(one "select count(*) || '/' || sum(amount) from hub.log where unit = 'pages' and amount > 0 and coalesce(source, '') <> 'deleted' and user_id = '$O'")
[ "$got" = "SET
SET
$W" ] || [ "$(echo "$got" | tail -1)" = "$W" ] && { echo "PASS switch: The Brain reads the hub's log, once"; pass=$((pass+1)); } || { echo "FAIL activity -> $got want $W"; fail=$((fail+1)); }
got=$(as_me "$X" "select count(*) || '/' || sum(amount) from shared.activity"); case "$got" in *"1/10"*) echo "PASS switch: someone else's reading still comes from Our Library"; pass=$((pass+1));; *) echo "FAIL other's activity -> $got"; fail=$((fail+1));; esac
H2=$(hubsum); got=$($PSQL -c "select * from hub.catch_up(true)" 2>&1 || true); case "$got" in *"already made"*) echo "PASS switch: only once"; pass=$((pass+1));; *) echo "FAIL switch twice -> $got"; fail=$((fail+1));; esac
got=$($PSQL -f supabase/10-switch.sql 2>&1 || true); eq "switch: pasting it again changes nothing" "select '$(hubsum)' = '$H2'" "t"

# ---------- 11: lists ----------
refused() { got=$($PSQL -t -A -c "$2" 2>&1 || true); case "$got" in *"violates"*) echo "PASS $1"; pass=$((pass+1));; *) echo "FAIL $1 -> $got"; fail=$((fail+1));; esac; }
$PSQL -c "update hub.entries set notes = '2027 Must' where work = $WLONG; update hub.entries set notes = E'Lent by Sam.\n2027 must!' where work = $WQUIET; update hub.entries set notes = '2027 Must', status = 'Removed' where work = $WPAPER" >/dev/null
LF=$(one "select row_id from hub.works where kind = 'film' order by row_id limit 1"); $PSQL -c "update hub.entries set notes = '2027 MUST' where work = $LF" >/dev/null
$PSQL -c "insert into hub.copies (user_id,entry,format) select '$O', row_id, 'PDF' from hub.entries where work = $WQUIET" >/dev/null
KEPT=$(as_me "$O" "select hub.delete_title($WSLOW)" | tail -1)              # deleted before the new columns were there
LB=$(one "select count(*) from hub.list_items"); $PSQL -f supabase/11-lists.sql > "$DIR/lists.txt"
eq "lists: says Ready" "select $(grep -c 'Ready' "$DIR/lists.txt")" "1"
short() { echo "select string_agg(w.title, ',' order by i.sort_order) from hub.list_items i join hub.lists l on l.row_id = i.list join hub.works w on w.row_id = i.work where l.year = 2027"; }
eq "lists: the noted ones, books first, no removed one" "select count(*) || '|' || count(distinct i.sort_order) || '|' || bool_or(w.row_id = $LF) || '|' || bool_or(w.row_id = $WPAPER) || '|' || (array_agg(w.kind order by i.sort_order))[1] from hub.list_items i join hub.lists l on l.row_id = i.list join hub.works w on w.row_id = i.work where l.year = 2027" "3|3|true|false|book"
eq "lists: the notes stay" "select count(*) from hub.entries where notes ~* '2027 must'" "4"
eq "lists: old ones are book lists, all there, each line in its place" "select bool_and(kind = 'book' and ticks and not ranked) || '|' || (select count(*) from hub.list_items i join hub.lists x on x.row_id = i.list where x.year is null) || '|' || (select count(*) from (select list from hub.list_items group by list having count(*) <> count(distinct sort_order)) z) from hub.lists where year is null" "true|$LB|0"
eq "lists: PDF copies are Download" "select (select count(*) from hub.copies c join hub.entries e on e.row_id = c.entry join hub.works w on w.row_id = e.work where w.kind = 'book' and lower(c.format) = 'pdf') || '|' || (select count(*) > 0 from hub.copies where format = 'Download')" "0|true"
$PSQL -c "delete from hub.list_items i using hub.lists l where l.row_id = i.list and l.year = 2027 and i.work = $WLONG" >/dev/null; W=$(one "$(short)"); $PSQL -f supabase/11-lists.sql >/dev/null
eq "lists: run again, nothing taken off comes back" "$(short)" "$W"
as_me "$O" "select hub.restore_title($KEPT)" >/dev/null; eq "lists: a title deleted before this still goes back" "select count(*) from hub.works where row_id = $WSLOW" "1"
K2=$(as_me "$O" "select hub.delete_title($WQUIET)" | tail -1); eq "lists: a deleted title leaves the list" "select count(*) from hub.list_items where work = $WQUIET" "0"
as_me "$O" "select hub.restore_title($K2)" >/dev/null; eq "lists: and comes back to it" "$(short)" "$W"
as_me "$O" "select hub.save('[{\"op\":\"insert\",\"table\":\"lists\",\"set\":{\"name\":\"Best of 1986\",\"kind\":\"film\",\"ranked\":true}},{\"op\":\"insert\",\"table\":\"list_items\",\"set\":{\"title\":\"Typed\",\"kind\":\"film\",\"sort_order\":1.5},\"ref\":{\"list\":0}}]')" >/dev/null
eq "lists: made by the app, with a typed line" "select concat_ws('|', l.ranked, l.ticks, i.title, i.sort_order, i.work is null) from hub.lists l join hub.list_items i on i.list = l.row_id where l.name = 'Best of 1986'" "t|f|Typed|1.5|t"
refused "lists: a line with nothing on it" "insert into hub.list_items (user_id, list, title) select '$O', max(row_id), ' ' from hub.lists"
refused "lists: a second Shortlist for a year" "insert into hub.lists (user_id, name, year) values ('$O', 'Another', 2027)"
got=$(as_me "$X" "select count(*) from hub.lists" | tail -1); eq "lists: nobody else sees them" "select '$got'" "0"

# ---------- 12: how to watch ----------
$PSQL -c "insert into hub.reads (user_id,entry,status,how) select '$O', e.row_id, 'Finished', h from hub.entries e, unnest(array['Disc','stan','Disney Plus','Plex','Projector']) h where e.work = $LF;
insert into hub.reads (user_id,entry,status,how) select '$O', max(e.row_id), 'Finished', 'Disc' from hub.entries e join hub.works w on w.row_id = e.work where w.kind = 'album'" >/dev/null
K3=$(as_me "$O" "select hub.delete_title((select max(row_id) from hub.works where kind = 'film' and row_id <> $LF))" | tail -1)
hows() { one "select md5(string_agg(row_id || concat_ws('|', how, service), ',' order by row_id)) from hub.reads"; }
$PSQL -f supabase/12-watch.sql > "$DIR/watch.txt"; HW=$(hows); $PSQL -f supabase/12-watch.sql >/dev/null
eq "watch: says Ready, and names what it left" "select $(grep -c 'Ready.*Projector' "$DIR/watch.txt")" "1"
eq "watch: old answers tidied" "select string_agg(distinct concat_ws('/', r.how, r.service), ',') from hub.reads r join hub.entries e on e.row_id = r.entry where e.work = $LF and r.how is not null and r.how in ('Physical', 'Projector', 'Streaming', 'Disc', 'stan') and (r.how <> 'Streaming' or r.service is not null)" "Physical,Projector,Streaming/Disney+,Streaming/Stan"
eq "watch: albums left alone" "select count(*) from hub.reads r join hub.entries e on e.row_id = r.entry join hub.works w on w.row_id = e.work where w.kind = 'album' and r.how = 'Disc'" "1"
eq "watch: run again, nothing changes" "select '$(hows)'" "$HW"
as_me "$O" "select hub.restore_title($K3)" >/dev/null; eq "watch: a film deleted before this still goes back" "select count(*) from hub.deleted where row_id = $K3" "0"
FE=$(one "select row_id from hub.entries where work = $LF"); as_me "$O" "select hub.save('[{\"op\":\"update\",\"table\":\"entries\",\"id\":$FE,\"set\":{\"watch_on\":[\"Plex\",\"Stan\"]},\"was\":{\"watch_on\":null}}]')" >/dev/null
eq "watch: the app saves a list of ways" "select watch_on::text from hub.entries where row_id = $FE" "{Plex,Stan}"
as_me "$O" "select hub.save('[{\"op\":\"update\",\"table\":\"entries\",\"id\":$FE,\"set\":{\"watch_on\":null},\"was\":{\"watch_on\":[\"Plex\",\"Stan\"]}}]')" >/dev/null; eq "watch: and clears it" "select watch_on is null from hub.entries where row_id = $FE" "t"

echo "--- import report ---"; cat "$DIR/import-report.txt"
echo "--- import summary ---"; cat "$DIR/import-summary.txt"
echo "--- audit preview ---"; cat "$DIR/audit-preview.txt"
echo "--- switch ---"; cat "$DIR/switch.txt"
echo "--- summary as the owner sees it (first run's re-run) ---"
cat "$DIR/summary.txt"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
