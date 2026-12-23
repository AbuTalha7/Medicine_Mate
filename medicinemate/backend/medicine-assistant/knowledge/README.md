# Medicine label corpus audit

Corpus version `2026-12-20.3` contains six product-label records representing
three active ingredients. The records were retrieved by record ID from the
official openFDA Drug Label API on 2026-12-20; the source dataset reports
`2026-12-18` in `meta.last_updated`. The stored `revision_date` is
the record's `effective_time`, not a claim that the label is currently
marketed, FDA-approved, or the latest label for the product. `source_updated_at`
records the API dataset's `meta.last_updated` value at retrieval. Dates are
preserved per record. The API records contain no publication date, so each
`publication_date` is explicitly `null`; absent dates must remain `null`.

| Ingredient | Labeled product | Strength | Record ID | Effective date | Version |
|---|---|---:|---|---|---:|
| Aspirin | Low Dose Aspirin | 81 mg | `008ee85b-5cac-45a6-a857-a828f8125175` | 2024-04-16 | 3 |
| Aspirin | BAYER Aspirin Extra Strength Caplets | 500 mg | `4526b08f-a640-90b9-e063-6294a90a1189` | 2025-12-04 | 6 |
| Ibuprofen | Ibuprofen Dye Free | 200 mg | `4bd1345d-d116-426e-825f-bbf29381746a` | 2026-04-29 | 17 |
| Ibuprofen | Motrin IB Migraine | 200 mg | `460cceff-0b2e-cbfe-e063-6394a90aa46f` | 2025-12-22 | 4 |
| Acetaminophen | TYLENOL Extra Strength | 500 mg | `22d94fd9-9488-a812-e063-6394a90a7ffc` | 2024-11-07 | 11 |
| Acetaminophen | TYLENOL Regular Strength | 325 mg | `49576408-6940-93c6-e063-6394a90a6fa8` | 2026-01-26 | 10 |

The source record IDs, product names, generic/substance fields, active
ingredient sections, product NDCs, versions, `effective_time` dates, and
selected passage text were checked against those exact API records. Run
`python -m app.verify_catalog_sources` from this backend directory to repeat
the live source check. This check is informational and does not imply clinical
review.

## Coverage and limitations found

- Four original records were retained. Two acetaminophen labels were added so
  common `acetaminophen` and `Tylenol` queries resolve to multiple products
  and return ambiguity rather than silently selecting a formulation.
- Repeated ingredient names are intentional: these are different label
  records, strengths, products, or dosage forms, not duplicate record IDs.
- Existing records are excerpts, not full product labels. The 81 mg aspirin
  and dye-free ibuprofen warning excerpts were corrected to match exact
  contiguous source text; the other retained excerpts were confirmed as exact
  source substrings (whitespace-normalized).
- None of the six records provided a separate `adverse_reactions` or
  `drug_interactions` section in the API response. Side-effect and
  contraindication questions therefore abstain where the retained sections
  do not provide evidence. Drug-interaction and patient-specific combination
  questions are rejected. An absent section or a no-match result is not
  evidence that no side effect, contraindication, or interaction exists.
- No record was removed for age. The oldest effective date is 2024-04-16.
  The API returned that record on 2026-12-16, but that does not establish that
  its content is current for a product in commerce. Re-check source records
  and product labeling before any user-facing release.
- Brand aliases include normalized brand spellings and product/strength forms.
  The generic active ingredient is deliberately shared across matching
  records to preserve ambiguity. One-edit typos are not auto-corrected; they
  return insufficient evidence rather than risk a wrong-product match.

## Reuse and licensing

The openFDA terms describe most data as CC0/public domain unless otherwise
marked, but some label content may be supplied by third parties with separate
rights. This audit records provenance and the source terms; it is not a
record-specific legal rights opinion or permission to redistribute. Obtain
legal review of each selected record and intended use before publication or
forwarding excerpts to any model. The openFDA disclaimer says its data is
unvalidated and must not be relied on for medical-care decisions.

Every document has `clinically_reviewed: false`. No clinical accuracy,
completeness, safety, or clinical validation is claimed.
