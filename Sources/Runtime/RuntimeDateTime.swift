import Foundation

private let runtimeTimeZoneNominalTypeID = runtimeStableNominalTypeID(fqName: "java.util.TimeZone")
private let runtimeCalendarNominalTypeID = runtimeStableNominalTypeID(fqName: "java.util.Calendar")

final class RuntimeTimeZoneBox {
    let timeZone: Foundation.TimeZone
    let identifier: String

    init(_ timeZone: Foundation.TimeZone, identifier: String? = nil) {
        self.timeZone = timeZone
        self.identifier = identifier ?? timeZone.identifier
    }
}

// Week-derived field values captured when the calendar was last
// materialized (any read, setTimeInMillis, or creation). java.util.Calendar
// keeps these as computed field values until the next complete(); week-field
// writes that arrive before any read must resolve against this snapshot
// rather than the pending date, matching JDK stamp-based field selection.
struct RuntimeCalendarWeekSnapshot {
    var weekday: Int
    var weekOfYear: Int
    var yearForWeekOfYear: Int
    var weekOfMonth: Int
    var weekdayOrdinal: Int
}

// Keep the civil date basis while week-derived or DAY_OF_YEAR writes
// are pending. box.date is updated eagerly, so its year/month may have
// moved even though Java Calendar still has the original civil fields.
fileprivate struct RuntimeCalendarPendingCivilAnchor {
    var era: Int?
    var year: Int?
    var month: Int?

    init(components: DateComponents) {
        era = components.era
        year = components.year
        month = components.month
    }

    func apply(to components: inout DateComponents) {
        components.era = era
        components.year = year
        components.month = month
    }
}

// Keep the selected day group distinct from the retained week fields.
// A later civil YEAR/MONTH write does not select another day group.
fileprivate enum RuntimeCalendarSelectedDateGroup {
    case civil
    case week
    case dayOfYear(Int)
}

final class RuntimeCalendarBox {
    var calendar: Foundation.Calendar
    var date: Date
    var timeZoneIdentifier: String
    var weekSnapshot: RuntimeCalendarWeekSnapshot?
    var pendingWeekFields: [Int: Int] = [:]
    fileprivate var pendingCivilAnchor: RuntimeCalendarPendingCivilAnchor?
    fileprivate var selectedDateGroup: RuntimeCalendarSelectedDateGroup = .civil
    // Calendar field id (WEEK_OF_YEAR/WEEK_OF_MONTH/DAY_OF_WEEK_IN_MONTH) of
    // the week-field group most recently written via set(); DAY_OF_WEEK
    // writes resolve within that group. 0 selects the default
    // WEEK_OF_MONTH group, matching java.util.Calendar's stamp ordering.
    var weekFieldGroup = 0

    init(calendar: Foundation.Calendar, date: Date = Date(), timeZoneIdentifier: String? = nil) {
        self.calendar = calendar
        self.date = date
        self.timeZoneIdentifier = timeZoneIdentifier ?? calendar.timeZone.identifier
    }
}

private func runtimeTimeZoneBox(from raw: Int) -> RuntimeTimeZoneBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeTimeZoneBox.self)
}

private func runtimeCalendarBox(from raw: Int) -> RuntimeCalendarBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeCalendarBox.self)
}

private func requiredRuntimeTimeZone(_ raw: Int, symbol: String) -> RuntimeTimeZoneBox {
    guard let box = runtimeTimeZoneBox(from: raw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(symbol) received an invalid TimeZone handle")
    }
    return box
}

private func requiredRuntimeCalendar(_ raw: Int, symbol: String) -> RuntimeCalendarBox {
    guard let box = runtimeCalendarBox(from: raw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(symbol) received an invalid Calendar handle")
    }
    return box
}

private func runtimeTimeZoneOffset(milliseconds: Int, in timeZone: Foundation.TimeZone) -> Int {
    let timestamp = Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
    return timeZone.secondsFromGMT(for: timestamp) * 1_000
}

private func runtimeTimeZoneDaylightOffset(in timeZone: Foundation.TimeZone, at date: Date) -> Int {
    Int(timeZone.daylightSavingTimeOffset(for: date) * 1_000)
}

private func runtimeTimeZoneRawOffset(in timeZone: Foundation.TimeZone, at date: Date) -> Int {
    timeZone.secondsFromGMT(for: date) * 1_000 - runtimeTimeZoneDaylightOffset(in: timeZone, at: date)
}

private func runtimeDate(milliseconds: Int) -> Date {
    Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
}

private func runtimeEpochMilliseconds(_ date: Date) -> Int {
    // java.util.Calendar has integral millisecond precision. Foundation Date
    // round trips through Double seconds, so truncation can lose an exact
    // millisecond (especially near the Unix epoch and before the epoch).
    let milliseconds = (date.timeIntervalSince1970 * 1_000).rounded()
    guard milliseconds.isFinite, milliseconds >= Double(Int.min), milliseconds < Double(Int.max) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Calendar time is outside the supported range")
    }
    return Int(milliseconds)
}

private func runtimeCalendarComponents(_ box: RuntimeCalendarBox) -> DateComponents {
    box.calendar.dateComponents(in: box.calendar.timeZone, from: box.date)
}

private func runtimeCalendarField(_ field: Int, box: RuntimeCalendarBox) -> Int {
    let components = runtimeCalendarComponents(box)
    switch field {
    case 0: return (components.era ?? 1) == 0 ? 0 : 1
    case 1: return components.year ?? 1970
    case 2: return (components.month ?? 1) - 1
    case 3: return components.weekOfYear ?? 1
    case 4: return components.weekOfMonth ?? 1
    case 5: return components.day ?? 1
    case 6: return box.calendar.ordinality(of: .day, in: .year, for: box.date) ?? 1
    case 7: return components.weekday ?? 1
    case 8: return box.calendar.ordinality(of: .weekdayOrdinal, in: .month, for: box.date) ?? 1
    case 9: return (components.hour ?? 0) >= 12 ? 1 : 0
    case 10: return (components.hour ?? 0) % 12
    case 11: return components.hour ?? 0
    case 12: return components.minute ?? 0
    case 13: return components.second ?? 0
    case 14: return ((components.nanosecond ?? 0) + 500_000) / 1_000_000
    case 15: return runtimeTimeZoneRawOffset(in: box.calendar.timeZone, at: box.date)
    case 16: return runtimeTimeZoneDaylightOffset(in: box.calendar.timeZone, at: box.date)
    default:
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Calendar.get received unsupported field \(field)")
    }
}

private func runtimeCalendarMaterializeWeekFields(_ box: RuntimeCalendarBox) {
    let components = runtimeCalendarComponents(box)
    box.weekSnapshot = RuntimeCalendarWeekSnapshot(
        weekday: components.weekday ?? 1,
        weekOfYear: components.weekOfYear ?? 1,
        yearForWeekOfYear: components.yearForWeekOfYear ?? components.year ?? 1970,
        weekOfMonth: components.weekOfMonth ?? 1,
        weekdayOrdinal: components.weekdayOrdinal ?? 1
    )
    box.pendingWeekFields.removeAll()
    box.pendingCivilAnchor = nil
    box.selectedDateGroup = .civil
    box.weekFieldGroup = 0
}

private func runtimeCalendarClearWeekComponents(_ components: inout DateComponents) {
    components.weekday = nil
    components.weekdayOrdinal = nil
    components.weekOfYear = nil
    components.weekOfMonth = nil
    components.yearForWeekOfYear = nil
    components.quarter = nil
    components.isLeapMonth = nil
}

private func runtimeCalendarPendingWeekValue(_ field: Int, box: RuntimeCalendarBox) -> Int? {
    if let pending = box.pendingWeekFields[field] {
        return pending
    }
    guard let snapshot = box.weekSnapshot else {
        return nil
    }
    switch field {
    case 3: return snapshot.weekOfYear
    case 4: return snapshot.weekOfMonth
    case 7: return snapshot.weekday
    case 8: return snapshot.weekdayOrdinal
    default: return nil
    }
}

private func runtimeCalendarApplyPendingWeekGroup(
    to components: inout DateComponents,
    box: RuntimeCalendarBox
) {
    box.pendingCivilAnchor?.apply(to: &components)
    let group = box.weekFieldGroup
    let (weekField, currentWeekValue): (Int, Int?)
    switch group {
    case 3: (weekField, currentWeekValue) = (3, components.weekOfYear)
    case 8: (weekField, currentWeekValue) = (8, components.weekdayOrdinal)
    default: (weekField, currentWeekValue) = (4, components.weekOfMonth)
    }
    let weekValue = runtimeCalendarPendingWeekValue(weekField, box: box) ?? currentWeekValue
    let weekday = runtimeCalendarPendingWeekValue(7, box: box) ?? components.weekday
    let year = components.year
    runtimeCalendarClearWeekComponents(&components)
    components.day = nil
    components.weekday = weekday
    switch group {
    case 3:
        components.yearForWeekOfYear = year
        components.weekOfYear = weekValue
        components.year = nil
        components.month = nil
    case 8:
        components.weekdayOrdinal = weekValue
    default:
        components.weekOfMonth = weekValue
    }
}

private func runtimeCalendarSetField(_ field: Int, value: Int, box: RuntimeCalendarBox) {
    var components = runtimeCalendarComponents(box)
    switch field {
    case 0:
        components.era = value
        box.pendingCivilAnchor?.era = value
    case 1:
        components.year = value
        box.pendingCivilAnchor?.year = value
    case 2:
        components.month = value + 1
        box.pendingCivilAnchor?.month = components.month
        switch box.selectedDateGroup {
        case .dayOfYear:
            return
        case .week where box.weekFieldGroup == 3:
            // WEEK_OF_YEAR excludes MONTH, but a later month-based group
            // still needs the explicitly written civil month.
            return
        default:
            break
        }
    case 3, 4, 7, 8:
        box.selectedDateGroup = .week
        if box.pendingCivilAnchor == nil {
            box.pendingCivilAnchor = RuntimeCalendarPendingCivilAnchor(components: components)
        }
        if field != 7 {
            box.weekFieldGroup = field
        }
        box.pendingWeekFields[field] = value
    case 5:
        // A later DAY_OF_MONTH write selects the civil month/day group.
        // Resolve it against pending civil fields, not the interim date.
        box.selectedDateGroup = .civil
        box.pendingCivilAnchor?.apply(to: &components)
        components.day = value
    case 6:
        // DAY_OF_YEAR selects its civil year, not the normalized date.
        if box.pendingCivilAnchor == nil {
            box.pendingCivilAnchor = RuntimeCalendarPendingCivilAnchor(components: components)
        }
        box.selectedDateGroup = .dayOfYear(value)
    case 9:
        let hour = components.hour ?? 0
        components.hour = (hour % 12) + value * 12
    case 10:
        let hour = components.hour ?? 0
        components.hour = (hour / 12) * 12 + value
    case 11: components.hour = value
    case 12: components.minute = value
    case 13: components.second = value
    case 14: components.nanosecond = value * 1_000_000
    case 15, 16:
        return
    default:
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Calendar.set received unsupported field \(field)")
    }
    // Re-resolve the selected group after a relevant civil write, preserving
    // the existing snapshot and pending week values. Clock writes keep the
    // already-resolved date and must not reinterpret its week components.
    switch box.selectedDateGroup {
    case .week where field == 1 || field == 2 || field == 3 || field == 4 || field == 7 || field == 8:
        runtimeCalendarApplyPendingWeekGroup(to: &components, box: box)
    case let .dayOfYear(dayOfYear) where field == 0 || field == 1 || field == 6:
        box.pendingCivilAnchor?.apply(to: &components)
        components.month = 1
        components.day = dayOfYear
        runtimeCalendarClearWeekComponents(&components)
    default:
        // Foundation also reports week-derived fields in date components.
        // Keep only the explicit selected group when resolving a new date.
        runtimeCalendarClearWeekComponents(&components)
    }
    if let updatedDate = box.calendar.date(from: components) {
        box.date = updatedDate
    }
}

// Java Calendar's day-based additions preserve the intended local date and
// wall time across offset transitions. For nonexistent wall dates (e.g. a
// skipped civil day), keep the unadjusted target if offset correction would
// leave the intended date, matching GregorianCalendar.add.
private func runtimeCalendarAddWallTime(_ seconds: Double, box: RuntimeCalendarBox) {
    guard seconds != 0 else { return }
    let original = box.date
    let timeZone = box.calendar.timeZone
    let originalOffset = timeZone.secondsFromGMT(for: original)
    let target = original.addingTimeInterval(seconds)
    let correction = originalOffset - timeZone.secondsFromGMT(for: target)
    let adjusted = target.addingTimeInterval(Double(correction))
    let intendedDay = ((original.timeIntervalSince1970 + Double(originalOffset) + seconds) / 86_400).rounded(.down)
    let adjustedDay = ((adjusted.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: adjusted))) / 86_400).rounded(.down)
    box.date = intendedDay == adjustedDay ? adjusted : target
}

private func runtimeCalendarAddField(_ field: Int, amount: Int, box: RuntimeCalendarBox) {
    let component: Foundation.Calendar.Component
    switch field {
    case 0: component = .era
    case 1: component = .year
    case 2: component = .month
    case 3: component = .weekOfYear
    case 4: component = .weekOfMonth
    case 5, 6, 7: component = .day
    case 8:
        runtimeCalendarAddWallTime(Double(amount) * 604_800, box: box)
        return
    case 9:
        runtimeCalendarAddWallTime(Double(amount) * 43_200, box: box)
        return
    case 10, 11: component = .hour
    case 12: component = .minute
    case 13: component = .second
    case 14:
        // Calendar.MILLISECOND is an elapsed millisecond, not a nanosecond.
        box.date = box.date.addingTimeInterval(Double(amount) / 1_000)
        return
    default:
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: Calendar.add received unsupported field \(field)")
    }
    if let updatedDate = box.calendar.date(byAdding: component, value: amount, to: box.date) {
        box.date = updatedDate
    }
}

@_cdecl("__kk_time_zone_get_default")
public func __kk_time_zone_get_default() -> Int {
    registerRuntimeObject(RuntimeTimeZoneBox(.current), typeID: runtimeTimeZoneNominalTypeID)
}

// java.util.TimeZone accepts a case-sensitive GMT custom ID with one/two
// hour digits, optional two minute digits (with or without a colon), and
// normalizes it to GMT±HH:mm. Foundation's parser is not the Java grammar.
private func runtimeJavaCustomTimeZone(_ id: String) -> RuntimeTimeZoneBox? {
    let bytes = Array(id.utf8)
    guard bytes.count >= 5, bytes.prefix(3).elementsEqual([0x47, 0x4D, 0x54]),
          bytes[3] == 0x2B || bytes[3] == 0x2D else { return nil }
    let parts = bytes.dropFirst(4).split(separator: 0x3A, omittingEmptySubsequences: false)
    func decimal(_ digits: ArraySlice<UInt8>) -> Int? {
        guard !digits.isEmpty, digits.allSatisfy({ (0x30 ... 0x39).contains($0) }) else { return nil }
        return digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }
    let hours: Int
    let minutes: Int
    switch parts.count {
    case 1:
        let digits = parts[0]
        guard (1 ... 4).contains(digits.count) else { return nil }
        if digits.count <= 2 {
            guard let parsed = decimal(digits) else { return nil }
            hours = parsed
            minutes = 0
        } else {
            guard let h = decimal(digits.dropLast(2)),
                  let m = decimal(digits.suffix(2)) else { return nil }
            hours = h
            minutes = m
        }
    case 2:
        guard (1 ... 2).contains(parts[0].count), parts[1].count == 2,
              let h = decimal(parts[0]), let m = decimal(parts[1]) else { return nil }
        hours = h
        minutes = m
    default:
        return nil
    }
    guard hours <= 23, minutes <= 59 else { return nil }
    let sign = bytes[3] == 0x2D ? -1 : 1
    let seconds = sign * (hours * 3_600 + minutes * 60)
    // Foundation limits fixed offsets to ±18h. Do not fabricate a time zone
    // that Calendar would interpret incorrectly outside that range.
    guard let zone = Foundation.TimeZone(secondsFromGMT: seconds) else { return nil }
    let hourText = hours < 10 ? "0\(hours)" : "\(hours)"
    let minuteText = minutes < 10 ? "0\(minutes)" : "\(minutes)"
    let signText = sign < 0 ? "-" : "+"
    return RuntimeTimeZoneBox(zone, identifier: "GMT\(signText)\(hourText):\(minuteText)")
}

private func runtimeJavaTimeZone(_ id: String) -> RuntimeTimeZoneBox {
    let upper = id.uppercased()
    if ["GMT+", "GMT-", "UTC+", "UTC-", "UT+", "UT-"].contains(where: { upper.hasPrefix($0) }) {
        if let custom = runtimeJavaCustomTimeZone(id) { return custom }
    } else if let timeZone = Foundation.TimeZone(identifier: id) {
        return RuntimeTimeZoneBox(timeZone, identifier: id)
    }
    return RuntimeTimeZoneBox(Foundation.TimeZone(secondsFromGMT: 0)!)
}

@_cdecl("__kk_time_zone_get_time_zone")
public func __kk_time_zone_get_time_zone(_ idRaw: Int) -> Int {
    guard let id = runtimeStringBox(fromRaw: idRaw)?.value else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_time_zone_get_time_zone received invalid String handle")
    }
    return registerRuntimeObject(runtimeJavaTimeZone(id), typeID: runtimeTimeZoneNominalTypeID)
}

@_cdecl("__kk_time_zone_get_id")
public func __kk_time_zone_get_id(_ timeZoneRaw: Int) -> Int {
    runtimeMakeStringRaw(
        requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_time_zone_get_id").identifier
    )
}

@_cdecl("__kk_time_zone_get_raw_offset")
public func __kk_time_zone_get_raw_offset(_ timeZoneRaw: Int) -> Int {
    let timeZone = requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_time_zone_get_raw_offset").timeZone
    return runtimeTimeZoneRawOffset(in: timeZone, at: Date())
}

@_cdecl("__kk_time_zone_get_offset")
public func __kk_time_zone_get_offset(_ timeZoneRaw: Int, _ epochMilliseconds: Int) -> Int {
    runtimeTimeZoneOffset(
        milliseconds: epochMilliseconds,
        in: requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_time_zone_get_offset").timeZone
    )
}

@_cdecl("__kk_time_zone_get_display_name")
public func __kk_time_zone_get_display_name(
    _ timeZoneRaw: Int,
    _ inDaylight: Int,
    _ style: Int,
    _ localeRaw: Int
) -> Int {
    let box = requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_time_zone_get_display_name")
    let daylight = inDaylight != 0
    let nameStyle: Foundation.TimeZone.NameStyle
    if style == 1 {
        nameStyle = daylight ? .daylightSaving : .standard
    } else {
        nameStyle = daylight ? .shortDaylightSaving : .shortStandard
    }
    let locale = runtimeLocaleBox(from: localeRaw)?.locale
    let name = box.timeZone.localizedName(for: nameStyle, locale: locale) ?? box.timeZone.identifier
    return runtimeMakeStringRaw(name)
}

@_cdecl("__kk_calendar_create")
public func __kk_calendar_create(_ timeZoneRaw: Int) -> Int {
    let timeZoneBox = requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_calendar_create")
    var calendar = Foundation.Calendar(identifier: .gregorian)
    calendar.locale = runtimeDefaultFoundationLocale()
    calendar.timeZone = timeZoneBox.timeZone
    // Java Calendar starts at System.currentTimeMillis(), not a fractional
    // Foundation timestamp. Floor the current clock once before storing it.
    let nowMillis = Int((Date().timeIntervalSince1970 * 1_000).rounded(.down))
    let box = RuntimeCalendarBox(calendar: calendar, date: runtimeDate(milliseconds: nowMillis),
                                 timeZoneIdentifier: timeZoneBox.identifier)
    runtimeCalendarMaterializeWeekFields(box)
    return registerRuntimeObject(box, typeID: runtimeCalendarNominalTypeID)
}

// GregorianCalendar resolves an ambiguous wall-clock time to the later
// occurrence. Foundation date(from:) may return the earlier occurrence,
// including non-hour transitions. Only shift if the same local time exists
// on the other side of the next backwards offset transition.
private func runtimeCalendarLaterRepeatedTime(_ date: Date, in zone: Foundation.TimeZone) -> Date {
    guard let transition = zone.nextDaylightSavingTimeTransition(after: date) else { return date }
    let beforeOffset = zone.secondsFromGMT(for: date)
    let afterOffset = zone.secondsFromGMT(for: transition)
    let difference = beforeOffset - afterOffset
    guard difference > 0 else { return date }
    let later = date.addingTimeInterval(Double(difference))
    guard later >= transition, zone.secondsFromGMT(for: later) == afterOffset else { return date }
    return later
}

/// Atomically builds a calendar for explicit wall-clock fields so intermediate
/// normalization cannot disturb sibling fields (e.g. setting February before
/// the day on a 31st rolls the date into March). Out-of-range fields normalize
/// the way java.util.Calendar lenient mode does; a completely unresolvable
/// combination falls back to the epoch.
@_cdecl("__kk_calendar_create_fields")
public func __kk_calendar_create_fields(
    _ timeZoneRaw: Int,
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int,
    _ minute: Int,
    _ second: Int
) -> Int {
    let timeZoneBox = requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_calendar_create_fields")
    var calendar = Foundation.Calendar(identifier: .gregorian)
    calendar.locale = runtimeDefaultFoundationLocale()
    calendar.timeZone = timeZoneBox.timeZone
    var components = DateComponents()
    components.calendar = calendar
    components.timeZone = timeZoneBox.timeZone
    components.era = 1
    components.year = year
    components.month = month + 1
    components.day = day
    components.hour = hour
    components.minute = minute
    components.second = second
    components.nanosecond = 0
    let date = calendar.date(from: components).map {
        runtimeCalendarLaterRepeatedTime($0, in: calendar.timeZone)
    } ?? Date(timeIntervalSince1970: 0)
    let box = RuntimeCalendarBox(calendar: calendar, date: date, timeZoneIdentifier: timeZoneBox.identifier)
    runtimeCalendarMaterializeWeekFields(box)
    return registerRuntimeObject(box, typeID: runtimeCalendarNominalTypeID)
}

@_cdecl("__kk_calendar_get_time_in_millis")
public func __kk_calendar_get_time_in_millis(_ calendarRaw: Int) -> Int {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_time_in_millis")
    runtimeCalendarMaterializeWeekFields(box)
    return runtimeEpochMilliseconds(box.date)
}

@_cdecl("__kk_calendar_set_time_in_millis")
public func __kk_calendar_set_time_in_millis(_ calendarRaw: Int, _ value: Int) {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_set_time_in_millis")
    box.date = runtimeDate(milliseconds: value)
    runtimeCalendarMaterializeWeekFields(box)
}

@_cdecl("__kk_calendar_set_week_date")
public func __kk_calendar_set_week_date(_ calendarRaw: Int, _ weekYear: Int, _ weekOfYear: Int, _ dayOfWeek: Int) {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_set_week_date")
    var components = runtimeCalendarComponents(box)
    runtimeCalendarClearWeekComponents(&components)
    components.yearForWeekOfYear = weekYear
    components.weekOfYear = weekOfYear
    components.weekday = dayOfWeek
    components.year = nil
    components.month = nil
    components.day = nil
    if let updatedDate = box.calendar.date(from: components) {
        box.date = updatedDate
    }
    runtimeCalendarMaterializeWeekFields(box)
}

@_cdecl("__kk_calendar_get_field")
public func __kk_calendar_get_field(_ calendarRaw: Int, _ field: Int) -> Int {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_field")
    runtimeCalendarMaterializeWeekFields(box)
    return runtimeCalendarField(field, box: box)
}

@_cdecl("__kk_calendar_set_field")
public func __kk_calendar_set_field(_ calendarRaw: Int, _ field: Int, _ value: Int) {
    runtimeCalendarSetField(
        field,
        value: value,
        box: requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_set_field")
    )
}

@_cdecl("__kk_calendar_add_field")
public func __kk_calendar_add_field(_ calendarRaw: Int, _ field: Int, _ amount: Int) {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_add_field")
    runtimeCalendarMaterializeWeekFields(box)
    runtimeCalendarAddField(
        field,
        amount: amount,
        box: box
    )
}

// MARK: - Calendar field bounds (KUU-4288)
//
// JDK `java.util.GregorianCalendar` publishes fixed per-field bounds. The
// least-maximum column additionally folds in the 1582 Gregorian-cutover
// adjustment that the JDK derives from its hybrid Julian/Gregorian calendar;
// this runtime is proleptic Gregorian, so the cutover-adjusted constants
// (which assume the default Sunday/`minimalDaysInFirstWeek=1` week rules)
// are stored directly.
private let runtimeCalendarFieldMinValues = [0, 1, 0, 1, 0, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, -46_800_000, 0]
private let runtimeCalendarFieldMaxValues = [1, 292_278_994, 11, 53, 6, 31, 366, 7, 6, 1, 11, 23, 59, 59, 999, 50_400_000, 7_200_000]
private let runtimeCalendarFieldLeastMaxValues = [1, 292_269_054, 11, 50, 3, 28, 355, 7, 3, 1, 11, 23, 59, 59, 999, 50_400_000, 1_200_000]

private func runtimeCalendarFieldBound(_ values: [Int], _ field: Int, symbol: String) -> Int {
    guard values.indices.contains(field) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(symbol) received unsupported field \(field)")
    }
    return values[field]
}

private func runtimeCalendarRangeMaximum(
    _ component: Foundation.Calendar.Component,
    in parent: Foundation.Calendar.Component,
    field: Int,
    box: RuntimeCalendarBox
) -> Int {
    guard let range = box.calendar.range(of: component, in: parent, for: box.date) else {
        return runtimeCalendarFieldMaxValues[field]
    }
    return range.upperBound - 1
}

private func runtimeCalendarActualMaximumWeekOfYear(_ box: RuntimeCalendarBox) -> Int {
    let epochMs = runtimeCalendarEpochMilliseconds(box.date)
    let offsetMs = Int64(box.calendar.timeZone.secondsFromGMT(for: box.date)) * 1_000
    let local = runtimeCalendarLocalFields(epochMilliseconds: epochMs, offsetMilliseconds: offsetMs)
    let year = local.civil.year
    var jan1Components = DateComponents()
    jan1Components.calendar = box.calendar
    jan1Components.timeZone = box.calendar.timeZone
    jan1Components.year = Int(year)
    jan1Components.month = 1
    jan1Components.day = 1
    guard let jan1 = box.calendar.date(from: jan1Components), year > 0, year < 100_000 else { return 52 }
    var dayOfWeek = box.calendar.component(.weekday, from: jan1)
    dayOfWeek -= box.calendar.firstWeekday
    if dayOfWeek < 0 { dayOfWeek += 7 }
    let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    let magic = dayOfWeek + box.calendar.minimumDaysInFirstWeek - 1
    return (magic == 6 || (isLeap && (magic == 5 || magic == 12))) ? 53 : 52
}

/// Epoch milliseconds for `date`, saturated to stay clear of the
/// Double->Int64 trap at 2^63. Day-level precision is all the calendar
/// year-offset comparison needs, and this also serves instants far beyond
/// what `runtimeEpochMilliseconds` accepts.
private func runtimeCalendarEpochMilliseconds(_ date: Date) -> Int64 {
    let milliseconds = date.timeIntervalSince1970 * 1_000
    guard milliseconds.isFinite else { return 0 }
    if milliseconds >= 4.6e18 { return Int64.max }
    if milliseconds <= -4.6e18 { return Int64.min }
    return Int64(milliseconds.rounded(.towardZero))
}

private func runtimeCalendarFloorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
    value >= 0 ? value / divisor : -((-value + divisor - 1) / divisor)
}

/// Proleptic-Gregorian civil date for `days` days since 1970-01-01
/// (Howard Hinnant's algorithm). Needed because Foundation's calendar math
/// saturates around year 500k while JDK calendar bounds reach ~292 million.
private func runtimeCalendarCivilFromDays(_ days: Int64) -> (year: Int64, month: Int64, day: Int64) {
    let z = days + 719_468
    let era = runtimeCalendarFloorDiv(z, 146_097)
    let dayOfEra = z - era * 146_097
    let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    var year = yearOfEra + era * 400
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let monthPrime = (5 * dayOfYear + 2) / 153
    let day = dayOfYear - (153 * monthPrime + 2) / 5 + 1
    let month = monthPrime + (monthPrime < 10 ? 3 : -9)
    if month <= 2 { year += 1 }
    return (year, month, day)
}

private func runtimeCalendarDayOfYear(year: Int64, month: Int64, day: Int64) -> Int64 {
    let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    let cumulative = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
    var result = Int64(cumulative[Int(month) - 1]) + day
    if month > 2 && leap { result += 1 }
    return result
}

/// Local civil date and wall-clock fields for an epoch-millisecond instant,
/// split so no intermediate can overflow Int64 (the maximum instant plus a
/// positive zone offset would otherwise wrap).
private func runtimeCalendarLocalFields(
    epochMilliseconds: Int64,
    offsetMilliseconds: Int64
) -> (millisOfDay: Int64, civil: (year: Int64, month: Int64, day: Int64)) {
    let dayMilliseconds: Int64 = 86_400_000
    let epochDay = runtimeCalendarFloorDiv(epochMilliseconds, dayMilliseconds)
    let epochMillisOfDay = epochMilliseconds - epochDay * dayMilliseconds
    let shifted = epochMillisOfDay + offsetMilliseconds
    let shiftDays = runtimeCalendarFloorDiv(shifted, dayMilliseconds)
    return (
        shifted - shiftDays * dayMilliseconds,
        runtimeCalendarCivilFromDays(epochDay + shiftDays)
    )
}

private func runtimeCalendarYearOffsetInMillis(
    box: RuntimeCalendarBox,
    epochMilliseconds: Int64? = nil
) -> Int64 {
    let epochMs = epochMilliseconds ?? runtimeCalendarEpochMilliseconds(box.date)
    let offsetMs = Int64(box.calendar.timeZone.secondsFromGMT(for: box.date)) * 1_000
    let dayMs: Int64 = 86_400_000
    let local = runtimeCalendarLocalFields(epochMilliseconds: epochMs, offsetMilliseconds: offsetMs)
    let dayOfYear = runtimeCalendarDayOfYear(
        year: local.civil.year, month: local.civil.month, day: local.civil.day
    )
    return Int64(dayOfYear - 1) * dayMs + local.millisOfDay - offsetMs
}

private func runtimeCalendarActualMaximumYear(_ box: RuntimeCalendarBox) -> Int {
    let maxBox = RuntimeCalendarBox(
        calendar: box.calendar,
        date: runtimeDate(milliseconds: Int.max),
        timeZoneIdentifier: box.timeZoneIdentifier
    )
    let maxOffsetMs = Int64(box.calendar.timeZone.secondsFromGMT(for: maxBox.date)) * 1_000
    let maxLocal = runtimeCalendarLocalFields(
        epochMilliseconds: Int64.max, offsetMilliseconds: maxOffsetMs
    )
    var value = Int(maxLocal.civil.year)
    if runtimeCalendarYearOffsetInMillis(box: box)
        > runtimeCalendarYearOffsetInMillis(box: maxBox, epochMilliseconds: Int64.max) {
        value -= 1
    }
    return value
}

private func runtimeCalendarActualMaximum(_ field: Int, box: RuntimeCalendarBox) -> Int {
    switch field {
    case 1:
        return runtimeCalendarActualMaximumYear(box)
    case 2:
        return 11
    case 3:
        return runtimeCalendarActualMaximumWeekOfYear(box)
    case 4:
        return runtimeCalendarRangeMaximum(.weekOfMonth, in: .month, field: field, box: box)
    case 5:
        return runtimeCalendarRangeMaximum(.day, in: .month, field: field, box: box)
    case 6:
        return runtimeCalendarRangeMaximum(.day, in: .year, field: field, box: box)
    case 8:
        // The maximum is the number of occurrences of the current weekday,
        // not the largest ordinal reached by any weekday in this month.
        let components = runtimeCalendarComponents(box)
        let lastDay = runtimeCalendarRangeMaximum(.day, in: .month, field: 5, box: box)
        let day = components.day ?? 1
        return (components.weekdayOrdinal ?? 1) + (lastDay - day) / 7
    case 0, 7, 9, 10, 11, 12, 13, 14, 15, 16:
        return runtimeCalendarFieldBound(
            runtimeCalendarFieldMaxValues, field,
            symbol: "__kk_calendar_get_actual_maximum"
        )
    default:
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_calendar_get_actual_maximum received unsupported field \(field)")
    }
}

@_cdecl("__kk_calendar_get_time_zone")
public func __kk_calendar_get_time_zone(_ calendarRaw: Int) -> Int {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_time_zone")
    return registerRuntimeObject(
        RuntimeTimeZoneBox(box.calendar.timeZone, identifier: box.timeZoneIdentifier),
        typeID: runtimeTimeZoneNominalTypeID
    )
}

@_cdecl("__kk_calendar_set_time_zone")
public func __kk_calendar_set_time_zone(_ calendarRaw: Int, _ timeZoneRaw: Int) {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_set_time_zone")
    let timeZone = requiredRuntimeTimeZone(timeZoneRaw, symbol: "__kk_calendar_set_time_zone")
    box.calendar.timeZone = timeZone.timeZone
    box.timeZoneIdentifier = timeZone.identifier
}

@_cdecl("__kk_calendar_get_minimum")
public func __kk_calendar_get_minimum(_ calendarRaw: Int, _ field: Int) -> Int {
    _ = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_minimum")
    return runtimeCalendarFieldBound(
        runtimeCalendarFieldMinValues, field, symbol: "__kk_calendar_get_minimum"
    )
}

@_cdecl("__kk_calendar_get_maximum")
public func __kk_calendar_get_maximum(_ calendarRaw: Int, _ field: Int) -> Int {
    _ = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_maximum")
    return runtimeCalendarFieldBound(
        runtimeCalendarFieldMaxValues, field, symbol: "__kk_calendar_get_maximum"
    )
}

@_cdecl("__kk_calendar_get_greatest_minimum")
public func __kk_calendar_get_greatest_minimum(_ calendarRaw: Int, _ field: Int) -> Int {
    _ = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_greatest_minimum")
    return runtimeCalendarFieldBound(
        runtimeCalendarFieldMinValues, field, symbol: "__kk_calendar_get_greatest_minimum"
    )
}

@_cdecl("__kk_calendar_get_least_maximum")
public func __kk_calendar_get_least_maximum(_ calendarRaw: Int, _ field: Int) -> Int {
    _ = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_least_maximum")
    return runtimeCalendarFieldBound(
        runtimeCalendarFieldLeastMaxValues, field, symbol: "__kk_calendar_get_least_maximum"
    )
}

@_cdecl("__kk_calendar_get_actual_minimum")
public func __kk_calendar_get_actual_minimum(_ calendarRaw: Int, _ field: Int) -> Int {
    _ = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_actual_minimum")
    // JDK GregorianCalendar returns getMinimum(field) for every field except
    // DAY_OF_MONTH inside the 1582 cutover year (this runtime is proleptic
    // Gregorian and has no cutover), so the minimum table is authoritative.
    return runtimeCalendarFieldBound(
        runtimeCalendarFieldMinValues, field, symbol: "__kk_calendar_get_actual_minimum"
    )
}

@_cdecl("__kk_calendar_get_week_year")
public func __kk_calendar_get_week_year(_ calendarRaw: Int) -> Int {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_week_year")
    runtimeCalendarMaterializeWeekFields(box)
    let components = runtimeCalendarComponents(box)
    return components.yearForWeekOfYear ?? components.year ?? 1970
}

@_cdecl("__kk_calendar_get_actual_maximum")
public func __kk_calendar_get_actual_maximum(_ calendarRaw: Int, _ field: Int) -> Int {
    let box = requiredRuntimeCalendar(calendarRaw, symbol: "__kk_calendar_get_actual_maximum")
    // Bounds queries inspect the eagerly resolved date without clearing the
    // caller's pending field selection, like GregorianCalendar's normalized copy.
    return runtimeCalendarActualMaximum(field, box: box)
}
