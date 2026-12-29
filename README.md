# Veloce Q3 2026 — Order-to-Cash Reconciliation & Margin Diagnostic

An audit-ready Excel & Power Query financial diagnostic reconciling multi-channel e-commerce operations (Amazon, Flipkart, Myntra, and Website D2C) against bank settlement payouts, identifying root causes behind Q3 margin erosion, and quantifying a Q4 recovery roadmap.

![Executive Dashboard](Veloce_ODC_Project/screenshots/01_executive_dashboard.png)


## Executive KPI Summary (Jul–Sep 2026 | 2,400 Clean Orders)

| Metric | Value | Key Diagnostic |
| :--- | :---: | :--- |
| **Ops Gross Order Value** | ₹42,21,502 | Across 4 channels (Amazon, Flipkart, Myntra, D2C) |
| **Reconciled Bank Cash** | ₹18,47,482 | Tied to Finance Ledger (`2,425` settlement rows) |
| **Reconciliation Variance** | **₹0.00** | 100% order-to-cash tie-out |
| **Company Net Contribution** | **-₹3,70,642** | Excludes COGS on `355` missing-SKU orders (`₹9.14L` gross) |
| **Sep COD RTO Rate** | **30.62%** | Spiked `+10.9 pts` from Jul (`19.74%`) while Prepaid fell to `3.47%` |
| **Avoidable SLA Penalties** | **-₹81,300** | Primarily Flipkart (`₹55.1K`) & Myntra (`₹21.0K`) late dispatch fees |

## Technical Architecture & Workflow
* **ETL & Data Modeling (Power Query):** Ingested raw order logs, SKU cost master, warehouse notes, ad spend matrix, and bank settlement ledgers; pre-aggregated multi-row settlements (`Finance_Q3_Grouped`) to prevent many-to-many row duplication on merge.
* **Reconciliation Bridge (`Reconciliation_Bridge`):** Stepped from Ops Gross Order Value down through pre-ship cancellations, timing gaps (`₹3.35L`), settled RTO/returns, commissions, shipping, prior-period Q2 carryovers (`+₹45.6K`), and non-order deductions (`-₹1.78L`) to hit `₹0.00` variance.
* **Channel P&L (`Channel_PnL`):** Built dynamic `SUMIFS` models with locked structured references isolating channel-level unit economics (`Amazon +₹42.7K`, `Flipkart -₹73.6K`, `Myntra -₹57.9K`, `D2C -₹96.9K`).
* **Exception Handling (`Exception_Missing_COGS`):** Isolated `355` orders across 4 newly launched SKUs missing landed costs to prevent silent margin distortion.

## Key Insights & Q4 Recovery Plan (₹3.0L–₹3.5L+ Target)
1. **Gate COD on Flipkart & D2C:** Implement OTP/WhatsApp verification and prepaid incentives to pull COD RTO from `30.6%` back below `20%`.
2. **Reallocate Ad Spend:** Performance ads surged `+64.6%` (Jul → Sep) vs. `+22.2%` order growth; roll back unprofitable Flipkart PLA (`+88.6%`) and D2C (`+96.4%`) spend toward July baselines and test scaling Amazon.
3. **Eliminate SLA Penalties:** Enforce daily warehouse dispatch cutoffs on Flipkart and Myntra to recover `₹81.3K`/quarter directly to cash.
4. **Close Missing-COGS Audit:** Finalize landed unit costs for the 4 exception SKUs (`WLT-SLM-03`, `BLT-PRM-40`, `WTC-AUTO-04`, `BPK-USB-03`).

## Supporting Views
* **Reconciliation Bridge:** `screenshot/02_reconciliation_bridge.png`
* **Channel P&L:** `screenshot/03_channel_pnl.png`
* **Full Excel Workbook:** `Veloce_Q3_2026_O2C_Reconciliation_Dashboard.xlsx`
