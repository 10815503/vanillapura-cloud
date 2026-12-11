-- T-DB-04: passwords are stored only as bcrypt hashes and verify correctly
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM app_users WHERE password_hash NOT LIKE '$2a$10$%';
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL: % users without a bcrypt hash', n; END IF;
END $$;

SELECT CASE WHEN count(*) = 1 THEN 'ok' ELSE 'FAIL' END AS correct_password_accepted
FROM app_users WHERE email = 'staff@vanillapura.test'
  AND password_hash = crypt(:'staff_password', password_hash) \gset
SELECT CASE WHEN count(*) = 0 THEN 'ok' ELSE 'FAIL' END AS wrong_password_rejected
FROM app_users WHERE email = 'staff@vanillapura.test'
  AND password_hash = crypt('wrong-password', password_hash) \gset

SELECT (:'correct_password_accepted' = 'ok' AND :'wrong_password_rejected' = 'ok') AS passed \gset
\if :passed
  \echo 'PASS T-DB-04: bcrypt hashes only; correct password accepted, wrong password rejected'
\else
  \echo 'FAIL T-DB-04: password check did not behave as expected'
  SELECT 1/0;
\endif
