-- ============================================================================
-- 01_schema_load.sql
-- Project : Veloce Lifestyle Q3 2026 — Order-to-Cash (O2C) Reconciliation
-- Purpose : Create database schema (4 raw tables) & run post-load sanity checks
-- Dialect : MySQL 8.0+ / 9.x
-- ============================================================================

CREATE DATABASE IF NOT EXISTS veloce_o2c;
USE veloce_o2c;

-- 1. Raw Ops Orders (2,463 raw rows; no PK because 35 exact duplicates exist in raw dump)
DROP TABLE IF EXISTS raw_orders_q3;
CREATE TABLE raw_orders_q3 (
    Order_ID           VARCHAR(30),
    Order_Date         DATE,
    Channel            VARCHAR(40),
    SKU_Code           VARCHAR(30),
    Payment_Mode       VARCHAR(20),
    Order_Status       VARCHAR(30),
    Return_Reason      VARCHAR(100),
    Quantity           INT,
    Unit_Selling_Price DECIMAL(12,2),
    Customer_City      VARCHAR(50),
    Customer_Zone      VARCHAR(30),
    Customer_Tag       VARCHAR(50)
);

-- 2. Raw Finance Settlements (2,425 rows; exact ledger total = INR 18,47,482.46)
DROP TABLE IF EXISTS raw_finance_settlements;
CREATE TABLE raw_finance_settlements (
    Settlement_ID                VARCHAR(30) PRIMARY KEY,
    Settlement_Date              DATE,
    Order_ID                     VARCHAR(30),
    Channel                      VARCHAR(40),
    Transaction_Type             VARCHAR(80),
    Gross_Credit_INR             DECIMAL(12,2),
    Marketplace_Commission_INR   DECIMAL(12,2),
    Shipping_And_Reverse_Fee_INR DECIMAL(12,2),
    Penalty_Or_Other_Fee_INR     DECIMAL(12,2),
    Net_Bank_Payout_INR          DECIMAL(12,2)
);

-- 3. Raw SKU Cost Master (13 rows; no PK on SKU_Code because BPK-LPT-01 has 2 effective-date rows)
DROP TABLE IF EXISTS raw_sku_cost_master;
CREATE TABLE raw_sku_cost_master (
    SKU_Code           VARCHAR(30),
    Product_Name       VARCHAR(100),
    Category           VARCHAR(50),
    Unit_COGS_INR      DECIMAL(10,2),
    Packaging_Cost_INR DECIMAL(10,2),
    Weight_Grams       INT,
    Effective_From     DATE,
    Status             VARCHAR(20)
);

-- 4. Marketing Ad Spend Matrix (15 rows; total Q3 spend = INR 14,33,000.00)
DROP TABLE IF EXISTS raw_ad_spend_matrix;
CREATE TABLE raw_ad_spend_matrix (
    Month_Label             VARCHAR(15),
    Channel                 VARCHAR(40),
    Marketing_Channel_Label VARCHAR(60),
    Spend_Type              VARCHAR(30),
    Ad_Spend_INR            DECIMAL(12,2)
);

-- ============================================================================
-- DATA LOAD NOTE
-- Load the 4 CSV files from /data/ using LOAD DATA INFILE, Table Data Import,
-- or the companion insert script (01_load_all_veloce_data.sql), then run below:
-- ============================================================================

-- Verification 1: Row counts (Expected: 2463, 2425, 13, 15)
SELECT 'raw_orders_q3' AS table_name, COUNT(*) AS row_cnt FROM raw_orders_q3
UNION ALL SELECT 'raw_finance_settlements', COUNT(*) FROM raw_finance_settlements
UNION ALL SELECT 'raw_sku_cost_master', COUNT(*) FROM raw_sku_cost_master
UNION ALL SELECT 'raw_ad_spend_matrix', COUNT(*) FROM raw_ad_spend_matrix;

-- Verification 2: Bank ledger total sanity check (Expected: 1847482.46)
SELECT ROUND(SUM(Net_Bank_Payout_INR), 2) AS total_bank_payout_inr
FROM raw_finance_settlements;
