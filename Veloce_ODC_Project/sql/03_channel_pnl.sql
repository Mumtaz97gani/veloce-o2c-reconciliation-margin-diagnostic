-- ============================================================================
-- 03_channel_pnl.sql
-- Project : Veloce Lifestyle Q3 2026 — Order-to-Cash (O2C) Reconciliation
-- Purpose : Channel-wise P&L (CM2, CM3, Margin %) & Company Net Loss (-INR 3.71L)
-- ============================================================================

USE veloce_o2c;

WITH clean_orders AS (
    -- Block 1: Clean 2,400 Q3 orders
    SELECT DISTINCT
        TRIM(Order_ID) AS Order_ID,
        CASE LOWER(TRIM(Channel))
            WHEN 'amazon'        THEN 'Amazon'
            WHEN 'flipkart'      THEN 'Flipkart'
            WHEN 'myntra'        THEN 'Myntra'
            WHEN 'website (d2c)' THEN 'Website (D2C)'
            ELSE TRIM(Channel)
        END AS Channel,
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        TRIM(Order_Status)    AS Order_Status,
        Quantity,
        (Quantity * Unit_Selling_Price) AS Gross_Order_Value
    FROM raw_orders_q3
    WHERE Customer_Tag <> 'TEST ORDER - DO NOT SHIP'
      AND Order_Date BETWEEN '2026-07-01' AND '2026-09-30'
),
finance_q3_grouped AS (
    -- Block 2: Pre-aggregate Q3 order payouts to 1 row per Order_ID
    SELECT
        TRIM(Order_ID) AS Order_ID,
        SUM(Net_Bank_Payout_INR) AS net_payout_inr
    FROM raw_finance_settlements
    WHERE TRIM(Order_ID) <> 'NON-ORDER'
      AND TRIM(Transaction_Type) <> 'Sale Settlement (Prior Q2 Order)'
    GROUP BY TRIM(Order_ID)
),
clean_sku AS (
    -- Block 3: Active SKUs only (prevents BPK-LPT-01 duplication) + fix WLT-TAN-01 typo
    SELECT
        UPPER(TRIM(SKU_Code)) AS SKU_Code,
        CASE
            WHEN UPPER(TRIM(SKU_Code)) = 'WLT-TAN-01' AND Unit_COGS_INR = 2100 THEN 210.00
            ELSE Unit_COGS_INR
        END AS Unit_COGS_INR,
        Packaging_Cost_INR
    FROM raw_sku_cost_master
    WHERE TRIM(Status) = 'Active'
),
channel_orders AS (
    -- Block 4: Order-level financials aggregated cleanly to Channel grain (4 rows)
    SELECT
        o.Channel,
        COUNT(*) AS orders,
        SUM(o.Gross_Order_Value)           AS gov,
        SUM(COALESCE(f.net_payout_inr, 0)) AS order_net_payout,
        -- COGS applies only to Delivered orders (missing SKUs safely default to 0 here)
        SUM(CASE WHEN o.Order_Status = 'Delivered'
                 THEN COALESCE(s.Unit_COGS_INR, 0) * o.Quantity ELSE 0 END) AS delivered_cogs,
        -- Packaging applies to all shipped orders (everything except Cancelled Pre-Ship)
        SUM(CASE WHEN o.Order_Status <> 'Cancelled'
                 THEN COALESCE(s.Packaging_Cost_INR, 0) * o.Quantity ELSE 0 END) AS pkg_cost
    FROM clean_orders o
    LEFT JOIN finance_q3_grouped f ON o.Order_ID = f.Order_ID
    LEFT JOIN clean_sku s          ON o.SKU_Code = s.SKU_Code
    GROUP BY o.Channel
),
channel_non_order AS (
    -- Block 5a: Non-order platform deductions aggregated to Channel grain (4 rows)
    SELECT
        TRIM(Channel) AS Channel,
        SUM(Net_Bank_Payout_INR) AS non_order_fees
    FROM raw_finance_settlements
    WHERE TRIM(Order_ID) = 'NON-ORDER'
    GROUP BY TRIM(Channel)
),
channel_ads AS (
    -- Block 5b: Performance ads aggregated to Channel grain (4 rows)
    SELECT
        TRIM(Channel) AS Channel,
        SUM(Ad_Spend_INR) AS perf_ad_spend
    FROM raw_ad_spend_matrix
    WHERE TRIM(Spend_Type) = 'Performance Ads'
    GROUP BY TRIM(Channel)
),
channel_pnl AS (
    -- Block 6a: Safe 1-to-1 join across the 3 channel-level CTEs (zero fan-out)
    SELECT
        co.Channel,
        co.orders,
        co.gov,
        co.order_net_payout,
        COALESCE(cn.non_order_fees, 0)  AS non_order_fees,
        -co.delivered_cogs              AS delivered_cogs,
        -co.pkg_cost                    AS pkg_cost,
        (co.order_net_payout + COALESCE(cn.non_order_fees, 0)
         - co.delivered_cogs - co.pkg_cost) AS cm2_pre_ads,
        -COALESCE(ca.perf_ad_spend, 0)  AS ad_spend,
        (co.order_net_payout + COALESCE(cn.non_order_fees, 0)
         - co.delivered_cogs - co.pkg_cost
         - COALESCE(ca.perf_ad_spend, 0)) AS net_contribution
    FROM channel_orders co
    LEFT JOIN channel_non_order cn ON co.Channel = cn.Channel
    LEFT JOIN channel_ads ca       ON co.Channel = ca.Channel
),
unallocated_retainer AS (
    -- Block 6b: Brand-wide agency retainer (not tied to any single channel)
    SELECT SUM(Ad_Spend_INR) AS retainer_inr
    FROM raw_ad_spend_matrix
    WHERE TRIM(Spend_Type) = 'Unallocated Brand'
),
final_report AS (
    -- Combine 4 channels + Unallocated Brand row + Company Total row
    SELECT
        1 AS sort_rank,
        Channel, orders, gov, order_net_payout, non_order_fees,
        delivered_cogs, pkg_cost, cm2_pre_ads, ad_spend, net_contribution
    FROM channel_pnl

    UNION ALL

    SELECT
        2 AS sort_rank,
        'Unallocated Brand (Retainer)' AS Channel,
        0, 0, 0, 0, 0, 0, 0,
        -retainer_inr,
        -retainer_inr
    FROM unallocated_retainer

    UNION ALL

    SELECT
        3 AS sort_rank,
        'COMPANY TOTAL' AS Channel,
        SUM(orders),
        SUM(gov),
        SUM(order_net_payout),
        SUM(non_order_fees),
        SUM(delivered_cogs),
        SUM(pkg_cost),
        SUM(cm2_pre_ads),
        SUM(ad_spend) - (SELECT retainer_inr FROM unallocated_retainer),
        SUM(net_contribution) - (SELECT retainer_inr FROM unallocated_retainer)
    FROM channel_pnl
)
SELECT
    Channel,
    orders                        AS Orders,
    ROUND(gov, 2)                 AS GOV_INR,
    ROUND(order_net_payout, 2)    AS Order_Net_Payout,
    ROUND(non_order_fees, 2)      AS Non_Order_Fees,
    ROUND(delivered_cogs, 2)      AS Delivered_COGS,
    ROUND(pkg_cost, 2)            AS Packaging_Cost,
    ROUND(cm2_pre_ads, 2)         AS CM2_Pre_Ads,
    ROUND(ad_spend, 2)            AS Ad_Spend,
    ROUND(net_contribution, 2)    AS Net_Contribution,
    ROUND((net_contribution / NULLIF(gov, 0)) * 100, 2) AS Net_Margin_Pct
FROM final_report
ORDER BY sort_rank, net_contribution DESC;
