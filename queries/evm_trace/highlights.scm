; ==============================================================================
; Tree-sitter Highlights Query for EVM Execution Traces (evm_trace)
; Neovim Tree-sitter uses last-match-wins precedence: generic fallbacks come first,
; followed by context-specific overrides.
; ==============================================================================

; --- Fallback Identifiers, Hex, Numbers & Strings ---
(identifier) @variable
(hex_literal) @property
(raw_hex) @property
(number) @number
(boolean) @boolean
(string) @string
(template_value) @string
(revert_message) @string
(log_line) @string

; --- Comments & Tree Guides ---
(comment) @comment
(tree_guide) @comment

; --- Operators & Arrows ---
"::" @operator
"@" @operator
(creation_arrow) @operator
(return_arrow) @operator
(change_arrow) @operator

; --- Brackets & Delimiters ---
"[" @punctuation.bracket
"]" @punctuation.bracket
"{" @punctuation.bracket
"}" @punctuation.bracket
"(" @punctuation.bracket
")" @punctuation.bracket
":" @punctuation.delimiter
"," @punctuation.delimiter

; --- Keywords & Control Flow ---
(keyword) @keyword
(header_keyword) @keyword
(call_type) @keyword
(storage_keyword) @keyword
(status_keyword) @keyword
(revert_keyword) @keyword
(bytes_keyword) @keyword

; --- Contracts & Types ---
(call_expression
  target: (identifier) @type)

(emit_trace
  name: (identifier) @type)

(labeled_address
  label: (identifier) @type)

(creation_trace
  contract: (identifier) @type)

(creation_trace
  contract: (template_value) @type)

(compile_entry
  (identifier) @type)

(struct_value
  name: (identifier) @type)

(status_entry
  (string) @string)

; --- Functions & Selectors ---
(call_expression
  function: (identifier) @function.method)

(call_expression
  function: (hex_selector) @function.method)

(custom_error
  name: (identifier) @function.method)

; --- Addresses & Storage Slots ---
(call_expression
  target: (hex_literal) @property)

(labeled_address
  address: (hex_literal) @property)

(creation_trace
  address: (hex_literal) @property)

(storage_change
  slot: (identifier) @property)

(storage_change
  slot: (hex_literal) @property)

(storage_change
  slot: (number) @property)

(data_entry
  value: (hex_literal) @property)

; --- Parameters & Labels ---
(named_argument
  name: (identifier) @variable)

(struct_field
  name: (identifier) @variable)

(topic_entry
  index: (number) @variable
  value: (hex_literal) @property)

; --- Gas, Amounts, Wei & Storage Values ---
(gas
  amount: (number) @number)

(estimate_value) @number

(scientific_estimate
  estimate: (estimate_value) @number)

(number_with_estimate
  value: (number) @number
  estimate: (scientific_estimate) @number)

(storage_change
  before: (hex_literal) @number)

(storage_change
  before: (number) @number)

(storage_change
  after: (hex_literal) @number)

(storage_change
  after: (number) @number)
