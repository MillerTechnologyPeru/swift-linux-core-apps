//
//  NightLightTests.swift
//  CoreApps
//

import Foundation
import Testing
@testable import SettingsCore

@Test func warmthIsTheOtherWayRoundFromTemperature() {
    #expect(NightLight.warmth(4700) == 0)
    #expect(NightLight.warmth(1700) == 1)
    #expect(NightLight.warmth(6500) == 0)
    #expect(NightLight.temperature(0) == 4700)
    #expect(NightLight.temperature(NightLight.warmth(2700)) == 2700)
}

@Test func timesAreHoursOfADay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let noon = Date(timeIntervalSince1970: 1_782_043_200)
    let evening = NightLight.date(hours: 20.5, calendar: calendar, now: noon)
    #expect(calendar.component(.hour, from: evening) == 20)
    #expect(calendar.component(.minute, from: evening) == 30)
    #expect(NightLight.hours(evening, calendar: calendar) == 20.5)
}
