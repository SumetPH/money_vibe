# transaction-form-validation Specification

## Purpose
Ensure income and expense entries have a category when submitted through the transaction form.

## Requirements

### Requirement: Category selection for income and expenses
The transaction form SHALL require a category of the selected type for income and expenses only. The category field SHALL display its label without an asterisk.

#### Scenario: Missing category on create or edit
- **WHEN** an otherwise valid income or expense has no available category selected, including a legacy entry or an empty picker
- **THEN** saving displays “กรุณาเลือกหมวดหมู่” and preserves the open form and inputs without writes or callbacks, even offline

#### Scenario: Type change
- **WHEN** a user switches from expense to income or vice versa
- **THEN** the previous selection clears and saving requires a fresh selection

#### Scenario: Valid category
- **WHEN** a user saves a valid categorized income or expense
- **THEN** the existing optimistic or callback-based save proceeds with the selected category and retains its network failure handling

#### Scenario: Other types
- **WHEN** a transfer, exchange, debt payment, debt transfer or balance adjustment is otherwise valid
- **THEN** saving succeeds without requiring a category
