///|
test "B2: disabled pressables are dimmed once (style opacity wins over host fallback)" {
  // Unstyled disabled button: host fallback dim.
  assert_eq(disabled_dim_factor(true, 1.0), 0.45)
  // Kit already applied disabled:opacity-65: no second dim (0.65, not 0.29).
  assert_eq(disabled_dim_factor(true, 0.65), 1.0)
  // Not disabled / not a pressable: untouched.
  assert_eq(disabled_dim_factor(false, 1.0), 1.0)
  assert_eq(disabled_dim_factor(false, 0.5), 1.0)
}
