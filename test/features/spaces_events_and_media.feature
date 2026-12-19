Feature: Spaces, weekly study, and composer media edges
  Fast in-memory coverage for the spaces directory, Bema weekly study,
  space-filtered reflections, and composer edge cases. V2 has no Events
  RSVP list or composer attach-media control.

  Scenario: Spaces directory lists sanctuary spaces in sort order
    Given the belong signed in demo is running
    Then I see {'Reading table'} text
    And I see {'Prayer'} text
    And I see {'Study'} text
    And I see {'All spaces'} text

  Scenario: Bema weekly study card is visible on the home feed
    Given the Bema tenant pack demo is running
    Then I see {'Weekly Study Gathering'} text

  Scenario: Switching spaces hides reflections from other spaces
    Given the community feed demo is running
    When I type {'A reading table note'} in the composer
    And I send the composer and wait
    Then I see {'A reading table note'} text
    When Maya selects the Prayer space
    And I type {'A prayer space note'} in the composer
    And I send the composer and wait
    Then I see {'A prayer space note'} text
    And I don't see {'A reading table note'} text
    When I select the Study space
    Then I don't see {'A prayer space note'} text
    And I don't see {'A reading table note'} text
    When I select all spaces
    Then I see {'A reading table note'} text
    And I see {'A prayer space note'} text

  Scenario: Empty composer submit is refused
    Given the community feed demo is running
    When I tap send on the composer
    Then I see {'Write something before sending.'} text
    And I see {'No notes yet'} text

  Scenario: Long composer input still publishes once
    Given the community feed demo is running
    When I type a long reflection in the composer
    And I send the composer and wait
    Then the long reflection appears once

  Scenario: Empty calm media stays collapsed and composer attach is absent
    Given the belong signed in demo is running
    Then I don't see {'Calm media'} text
    And I don't see {'Attach media'} text
    And the composer has no attach-media control
