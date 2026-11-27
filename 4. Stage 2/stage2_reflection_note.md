# Stage 2 reflection

1. **Initial estimate:** I did not record a numeric estimate before starting the calculations, so I cannot compare the result to an honest pre-analysis guess.
2. **Result:** The clean loan book is ₹9,745,135,816.49; the reconstructed October gross NPA is ₹361,835,198.99 (529 loans; 3.7130%).
3. **Reconciliation:** Finance reports ₹300,211,953.77 (413 loans; 3.0806%); Risk reports ₹430,734,123.24 (591 loans; 4.4200%). Their files contain all 8,266 loan rows, so the NPA amount must be summed only for rows classified `NPA`.
4. **What stood out:** NPA rates are higher for loans sanctioned in the last five days of the month in both sourcing channels; digital groups are much smaller, so this is a warning signal, not proof of cause.
5. **Method:** Successful, unreversed receipts were allocated to the oldest scheduled instalments; DPD was measured at each month-end and NPA status was propagated across linked borrower loans.
