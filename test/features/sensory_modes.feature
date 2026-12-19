Feature: Sensory theme modes

  Background:
    Given the default sensory demo is running

  Scenario: Sage mode paints from theme tokens
    Given the sensory mode is sage
    When the home screen renders
    Then the scaffold uses sage theme tokens
    And the home screen has no hardcoded colors

  Scenario: Tenant palette overrides mode colors
    Given the sensory mode is sage
    And the tenant palette is alt_demo
    When the home screen renders
    Then the scaffold uses the tenant sage primary color

  Scenario: Reduced motion hides the empty calm media frame
    Given reduced motion is enabled
    When a calm media post renders
    Then the calm media post shows a still image not animation