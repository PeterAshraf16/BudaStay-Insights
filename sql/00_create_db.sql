-- 00_create_db.sql
-- Creates the BudaStay database and its three layers (schemas):
--   raw   = files loaded as they are, all columns text
--   stage = cleaned and typed data
--   dwh   = star schema for reporting (Power BI reads this)
-- Safe to run again: it only creates what does not exist yet.

IF DB_ID(N'BudaStay') IS NULL
    CREATE DATABASE BudaStay;
GO

-- The warehouse can always be reloaded from the files, so no full transaction log is needed.
-- SIMPLE recovery keeps the log small during big loads (calendar, stop_times).
ALTER DATABASE BudaStay SET RECOVERY SIMPLE;
GO

USE BudaStay;
GO

IF SCHEMA_ID(N'raw')   IS NULL EXEC (N'CREATE SCHEMA raw');
IF SCHEMA_ID(N'stage') IS NULL EXEC (N'CREATE SCHEMA stage');
IF SCHEMA_ID(N'dwh')   IS NULL EXEC (N'CREATE SCHEMA dwh');
GO
