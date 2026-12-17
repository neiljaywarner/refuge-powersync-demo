Feature: Large text accessibility layout

  Background:
    Given the default sensory demo is running

  Scenario: Largest font scale uses the large-text home layout without overflow
    Given the font scale is largest
    When the home screen renders at phone width
    Then the large text home layout is visible
    And the home screen has no layout overflow