-- ============================================================================
-- 04_data_quality_audits.sql
-- Project : Veloce Lifestyle Q3 2026 — Order-to-Cash (O2C) Reconciliation
-- Purpose : 4 Automated Data Quality & Financial Risk Audits
-- ============================================================================

USE veloce_o2c;

-- ----------------------------------------------------------------------------
-- AUDIT 1: Missing-COGS Exception Orders (Anti-Join Pattern)
-- Catches Q3 orders whose SKU is missing from the Active Warehouse Cost Master
-- Expected: 4 SKUs, 355 orders, INR 9,14,080.00 gross value at risk
-- ----------------------------------------------------------------------------
WITH clean_orders AS (
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        Quantity,
        (Quantity * Unit_Selling_Price) AS Gross_Order_Value
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
active_sku AS (
    SELECT DISTINCT UPPER(TRIM(SKU_Code)) AS SKU_Code
    FROM raw_sku_cost_master
    WHERE TRIM(Status) = 'Active'
)
SELECT
    o.SKU_Code,
    COUNT(*)                           AS missing_orders,
    SUM(o.Quantity)                    AS total_qty,
    ROUND(SUM(o.Gross_Order_Value), 2) AS gross_at_risk_inr
FROM clean_orders o
LEFT JOIN active_sku s ON o.SKU_Code = s.SKU_Code
WHERE s.SKU_Code IS NULL
GROUP BY o.SKU_Code
ORDER BY gross_at_risk_inr DESC;


-- ----------------------------------------------------------------------------
-- AUDIT 2: COGS Typo / Outlier Detector (INNER JOIN + HAVING Pattern)
-- Flags any active SKU where raw Unit_COGS_INR exceeds Avg Unit Selling Price
-- Expected: WLT-TAN-01 (INR 2,100.00 vs avg selling price INR 622.35 -> 337.43%)
-- ----------------------------------------------------------------------------
WITH clean_orders AS (
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        Unit_Selling_Price
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
active_sku_raw AS (
    SELECT
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        TRIM(Product_Name)    AS Product_Name,
        Unit_COGS_INR
    FROM raw_sku_cost_master
    WHERE TRIM(Status) = 'Active'
)
SELECT
    o.SKU_Code,
    s.Product_Name,
    s.Unit_COGS_INR,
    COUNT(*)                                                                  AS orders,
    ROUND(AVG(o.Unit_Selling_Price), 2)                                       AS avg_selling_price,
    ROUND((s.Unit_COGS_INR / NULLIF(AVG(o.Unit_Selling_Price), 0)) * 100, 2)  AS cogs_to_price_pct
FROM clean_orders o
INNER JOIN active_sku_raw s ON o.SKU_Code = s.SKU_Code
GROUP BY o.SKU_Code, s.Product_Name, s.Unit_COGS_INR
HAVING s.Unit_COGS_INR > AVG(o.Unit_Selling_Price);


-- ----------------------------------------------------------------------------
-- AUDIT 3: Contradictory Payment vs. Return Tags & Unknown Payment Modes
-- Expected: 18 Prepaid orders tagged as COD refusal + 12 Unknown Payment Mode
-- ----------------------------------------------------------------------------
WITH clean_orders AS (
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        CASE LOWER(TRIM(Channel))
            WHEN 'amazon'        THEN 'Amazon'
            WHEN 'flipkart'      THEN 'Flipkart'
            WHEN 'myntra'        THEN 'Myntra'
            WHEN 'website (d2c)' THEN 'Website (D2C)'
            ELSE TRIM(Channel)
        END AS Channel,
        COALESCE(Payment_Mode, 'Unknown') AS Payment_Mode,
        Return_Reason,
        (Quantity * Unit_Selling_Price)   AS Gross_Order_Value
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
flagged_orders AS (
    SELECT
        CASE
            WHEN Payment_Mode = 'Unknown' THEN 'Unknown Payment Mode'
            ELSE 'Prepaid Tagged as COD Refusal'
        END AS Issue_Type,
        Channel,
        Gross_Order_Value
    FROM clean_orders
    WHERE (Payment_Mode = 'Prepaid' AND Return_Reason LIKE '%COD%')
       OR Payment_Mode = 'Unknown'
)
SELECT
    Issue_Type,
    Channel,
    COUNT(*)                         AS flagged_orders,
    ROUND(SUM(Gross_Order_Value), 2) AS gross_value_inr
FROM flagged_orders
GROUP BY Issue_Type, Channel
ORDER BY Issue_Type, flagged_orders DESC;


-- ----------------------------------------------------------------------------
-- AUDIT 4: Unsettled / Pending Cash Aging (Anti-Join + DATE_FORMAT + MIN/MAX)
-- Expected: 181 pending orders (INR 3,35,457.00), all from Sep 24-30 (T+7 cycle)
-- ----------------------------------------------------------------------------
WITH clean_orders AS (
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        Order_Date,
        TRIM(Order_Status) AS Order_Status,
        (Quantity * Unit_Selling_Price) AS Gross_Order_Value
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
settled_q3_orders AS (
    SELECT DISTINCT TRIM(Order_ID) AS Order_ID
    FROM raw_finance_settlements
    WHERE TRIM(Order_ID) <> 'NON-ORDER'
      AND TRIM(Transaction_Type) <> 'Sale Settlement (Prior Q2 Order)'
)
SELECT
    DATE_FORMAT(o.Order_Date, '%Y-%m') AS order_month,
    o.Order_Status,
    COUNT(*)                           AS pending_orders,
    MIN(o.Order_Date)                  AS earliest_order_date,
    MAX(o.Order_Date)                  AS latest_order_date,
    ROUND(SUM(o.Gross_Order_Value), 2) AS pending_gov_inr
FROM clean_orders o
LEFT JOIN settled_q3_orders f ON o.Order_ID = f.Order_ID
WHERE o.Order_Status <> 'Cancelled'
  AND f.Order_ID IS NULL
GROUP BY DATE_FORMAT(o.Order_Date, '%Y-%m'), o.Order_Status
ORDER BY order_month, pending_gov_inr DESC;
