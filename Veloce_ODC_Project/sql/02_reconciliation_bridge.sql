-- ============================================================================
-- 02_reconciliation_bridge.sql
-- Project : Veloce Lifestyle Q3 2026 — Order-to-Cash (O2C) Reconciliation
-- Purpose : Reconcile Ops Q3 Gross Order Value (INR 42.22L) to Actual Bank Cash
--           (INR 18.47L) with exactly INR 0.00 variance
-- ============================================================================

USE veloce_o2c;

WITH clean_orders AS (
    -- Block 1: Remove 35 exact duplicates, 6 test orders, and 22 Q2/Q4 rows -> 2,400 Q3 orders
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        Order_Date,
        CASE LOWER(TRIM(Channel))
            WHEN 'amazon'        THEN 'Amazon'
            WHEN 'flipkart'      THEN 'Flipkart'
            WHEN 'myntra'        THEN 'Myntra'
            WHEN 'website (d2c)' THEN 'Website (D2C)'
            ELSE TRIM(Channel)
        END AS Channel,
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        COALESCE(Payment_Mode, 'Unknown') AS Payment_Mode,
        TRIM(Order_Status) AS Order_Status,
        Quantity,
        Unit_Selling_Price,
        (Quantity * Unit_Selling_Price) AS Gross_Order_Value
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
finance_q3_grouped AS (
    -- Block 2: Pre-aggregate Q3 order settlements to 1 row per Order_ID (prevents GOV fan-out)
    SELECT
        TRIM(Order_ID) AS Order_ID,
        SUM(Gross_Credit_INR)             AS gross_credit_inr,
        SUM(Marketplace_Commission_INR)   AS commission_inr,
        SUM(Shipping_And_Reverse_Fee_INR) AS shipping_fee_inr,
        SUM(Net_Bank_Payout_INR)          AS net_payout_inr
    FROM raw_finance_settlements
    WHERE TRIM(Order_ID) <> 'NON-ORDER'
      AND TRIM(Transaction_Type) <> 'Sale Settlement (Prior Q2 Order)'
    GROUP BY TRIM(Order_ID)
),
master_reconciled AS (
    -- Block 3: Safe 1-to-1 LEFT JOIN preserving all 2,400 Q3 orders
    SELECT
        o.Order_ID,
        o.Gross_Order_Value,
        CASE
            WHEN o.Order_Status = 'Cancelled'       THEN 'Cancelled Pre-Ship'
            WHEN f.Order_ID IS NULL                 THEN 'Unsettled / Pending Cash'
            WHEN o.Order_Status = 'RTO'             THEN 'Settled RTO'
            WHEN o.Order_Status = 'Customer Return' THEN 'Settled Customer Return'
            ELSE 'Settled Delivered'
        END AS Recon_Status,
        COALESCE(f.commission_inr, 0)   AS commission_inr,
        COALESCE(f.shipping_fee_inr, 0) AS shipping_fee_inr,
        COALESCE(f.net_payout_inr, 0)   AS net_payout_inr
    FROM clean_orders o
    LEFT JOIN finance_q3_grouped f
           ON o.Order_ID = f.Order_ID
),
bridge_summary AS (
    -- Block 4: Calculate every bridge component + Q2 carryover + Non-Order fees + Bank total
    SELECT
        SUM(Gross_Order_Value)                                                                      AS ops_gross_value,
        SUM(CASE WHEN Recon_Status = 'Cancelled Pre-Ship'       THEN -Gross_Order_Value ELSE 0 END) AS less_cancelled,
        SUM(CASE WHEN Recon_Status = 'Unsettled / Pending Cash' THEN -Gross_Order_Value ELSE 0 END) AS less_pending_timing,
        SUM(CASE WHEN Recon_Status = 'Settled RTO'              THEN -Gross_Order_Value ELSE 0 END) AS less_settled_rto,
        SUM(CASE WHEN Recon_Status = 'Settled Customer Return'  THEN -Gross_Order_Value ELSE 0 END) AS less_settled_returns,
        SUM(commission_inr)                                                                         AS less_commission,
        SUM(shipping_fee_inr)                                                                       AS less_shipping,
        (SELECT SUM(Net_Bank_Payout_INR)
         FROM raw_finance_settlements
         WHERE TRIM(Transaction_Type) = 'Sale Settlement (Prior Q2 Order)')                         AS plus_q2_carryover,
        (SELECT SUM(Net_Bank_Payout_INR)
         FROM raw_finance_settlements
         WHERE TRIM(Order_ID) = 'NON-ORDER')                                                        AS less_non_order_deductions,
        (SELECT SUM(Net_Bank_Payout_INR)
         FROM raw_finance_settlements)                                                              AS actual_bank_ledger_total
    FROM master_reconciled
),
waterfall_totals AS (
    -- Block 5: Compute Q3 Order Payout and Total Reconciled Bank Cash from bridge lines above
    SELECT
        *,
        (ops_gross_value + less_cancelled + less_pending_timing
         + less_settled_rto + less_settled_returns
         + less_commission + less_shipping) AS q3_order_net_payout,
        (ops_gross_value + less_cancelled + less_pending_timing
         + less_settled_rto + less_settled_returns
         + less_commission + less_shipping
         + plus_q2_carryover + less_non_order_deductions) AS total_reconciled_bank_cash
    FROM bridge_summary
)
-- Final Waterfall Output
SELECT '01. Ops Clean Q3 Gross Order Value (2,400 orders)' AS Bridge_Line_Item, ROUND(ops_gross_value, 2) AS Amount_INR FROM waterfall_totals
UNION ALL SELECT '02. Less: Cancelled Pre-Ship (95 orders)',                  ROUND(less_cancelled, 2) FROM waterfall_totals
UNION ALL SELECT '03. Less: Unsettled / Pending Cash (181 orders)',           ROUND(less_pending_timing, 2) FROM waterfall_totals
UNION ALL SELECT '04. Less: Settled RTO (368 orders)',                        ROUND(less_settled_rto, 2) FROM waterfall_totals
UNION ALL SELECT '05. Less: Settled Customer Returns (241 orders)',           ROUND(less_settled_returns, 2) FROM waterfall_totals
UNION ALL SELECT '06. Less: Marketplace Commission (Net)',                    ROUND(less_commission, 2) FROM waterfall_totals
UNION ALL SELECT '07. Less: Forward & Reverse Shipping Fees',                 ROUND(less_shipping, 2) FROM waterfall_totals
UNION ALL SELECT '08. = Q3 Order-Level Net Payout',                           ROUND(q3_order_net_payout, 2) FROM waterfall_totals
UNION ALL SELECT '09. Plus: Prior Q2 Orders Settled in July (45 rows)',       ROUND(plus_q2_carryover, 2) FROM waterfall_totals
UNION ALL SELECT '10. Less: Non-Order Deductions (15 rows)',                  ROUND(less_non_order_deductions, 2) FROM waterfall_totals
UNION ALL SELECT '11. = Total Reconciled Bank Cash',                          ROUND(total_reconciled_bank_cash, 2) FROM waterfall_totals
UNION ALL SELECT '12. Actual Finance Bank Ledger Total',                      ROUND(actual_bank_ledger_total, 2) FROM waterfall_totals
UNION ALL SELECT '13. Reconciliation Variance (Must be 0.00)',                ROUND(total_reconciled_bank_cash - actual_bank_ledger_total, 2) FROM waterfall_totals;
