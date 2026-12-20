/*
 * Copyright (c) 2026 Plenipo contributors
 *
 * Licensed under the EUPL, Version 1.2 or - as soon they will be approved by the European
 * Commission - subsequent versions of the EUPL (the "Licence"); You may not use this work
 * except in compliance with the Licence.
 *
 * You may obtain a copy of the Licence at:
 * https://joinup.ec.europa.eu/software/page/eupl
 *
 * Unless required by applicable law or agreed to in writing, software distributed under
 * the Licence is distributed on an "AS IS" basis, WITHOUT WARRANTIES OR CONDITIONS OF
 * ANY KIND, either express or implied. See the Licence for the specific language
 * governing permissions and limitations under the Licence.
 */
import Foundation
import struct OpenID4VP.SupportedTransactionDataType

/// The transaction data type of a Plenipo mandate (https://plenipo.net).
public let plenipoMandateTransactionDataType = "plenipo_mandate"

public extension SupportedTransactionDataType {
  /// Declared next to the QES types; the wallet kit hands its payload over as raw JSON.
  static var plenipoMandate: Self { try! .init(type: .init(value: plenipoMandateTransactionDataType)) }
}

/// What an AI agent may do on the person's behalf. The bank checks the hash of the exact bytes, so every
/// field that limits the agent is shown; a mandate with a member this build does not know is not mapped,
/// and the request is declined rather than shown in part.
public struct PlenipoMandateDomain: Sendable, Equatable {
  public let mandateId: String
  public let purpose: String?
  public let actions: [String]
  /// Empty when any counterparty is allowed.
  public let counterparties: [String]
  /// Payee accounts (IBAN and holder); empty when any account is allowed.
  public let accounts: [PlenipoAccountDomain]
  public let limits: PlenipoLimitsDomain?
  /// Seconds since the epoch.
  public let notBefore: Int64
  public let expiresAt: Int64
  /// Nil when the agent may not delegate.
  public let maxDelegationDepth: Int?
  public let legalPrincipal: PlenipoLegalPrincipalDomain?
  public let transactionDataHashAlgorithms: [String]

  public init(
    mandateId: String,
    purpose: String?,
    actions: [String],
    counterparties: [String],
    accounts: [PlenipoAccountDomain] = [],
    limits: PlenipoLimitsDomain?,
    notBefore: Int64,
    expiresAt: Int64,
    maxDelegationDepth: Int?,
    legalPrincipal: PlenipoLegalPrincipalDomain?,
    transactionDataHashAlgorithms: [String]
  ) {
    self.mandateId = mandateId
    self.purpose = purpose
    self.actions = actions
    self.counterparties = counterparties
    self.accounts = accounts
    self.limits = limits
    self.notBefore = notBefore
    self.expiresAt = expiresAt
    self.maxDelegationDepth = maxDelegationDepth
    self.legalPrincipal = legalPrincipal
    self.transactionDataHashAlgorithms = transactionDataHashAlgorithms
  }
}

/// Amounts in ISO 4217 minor units.
public struct PlenipoLimitsDomain: Sendable, Equatable {
  public let currency: String
  public let perOperation: Int64?
  public let total: Int64?
  /// The most that can be spent in one calendar day, week (from Monday) and month, in UTC.
  public var perDay: Int64? = nil
  public var perWeek: Int64? = nil
  public var perMonth: Int64? = nil
  /// Number of calls that move money allowed under the mandate.
  public var maxOperations: Int64? = nil
  /// A payment above this amount needs the person's confirmation in the wallet.
  public var confirmAbove: Int64? = nil
}

/// A payee account: an IBAN in electronic form and the name of its holder.
public struct PlenipoAccountDomain: Sendable, Equatable {
  public let iban: String
  public let name: String
}

public struct PlenipoLegalPrincipalDomain: Sendable, Equatable {
  public let euid: String
  public let role: String?
}

private let mandateMembers: Set<String> = [
  "v", "id", "agent", "actions", "counterparties", "accounts", "limits", "nbf", "exp", "delegation", "purpose", "status", "principal"
]
private let limitMembers: Set<String> = [
  "currency", "per_operation", "total", "per_day", "per_week", "per_month", "max_operations", "confirm_above"
]
private let transactionMembers: Set<String> = ["type", "credential_ids", "transaction_data_hashes_alg", "mandate"]

public extension PlenipoMandateDomain {

  /// Nil when `jsonData` is not a `plenipo_mandate` this build can show in full.
  init?(jsonData: Data?) {
    guard
      let jsonData,
      let tx = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any],
      tx["type"] as? String == plenipoMandateTransactionDataType,
      Set(tx.keys).isSubset(of: transactionMembers),
      let mandate = tx["mandate"] as? [String: Any],
      Set(mandate.keys).isSubset(of: mandateMembers),
      mandate["v"] as? String == "0.1",
      let id = mandate["id"] as? String,
      let actions = Self.strings(mandate["actions"]), !actions.isEmpty,
      let nbf = Self.integer(mandate["nbf"]),
      let exp = Self.integer(mandate["exp"]), exp > nbf
    else { return nil }

    if mandate["purpose"] != nil && !(mandate["purpose"] is String) { return nil }
    var counterparties: [String] = []
    if let raw = mandate["counterparties"] {
      guard let list = Self.strings(raw), !list.isEmpty else { return nil }
      counterparties = list
    }
    var limits: PlenipoLimitsDomain?
    if let raw = mandate["limits"] {
      guard
        let l = raw as? [String: Any],
        Set(l.keys).isSubset(of: limitMembers),
        let currency = l["currency"] as? String,
        currency.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil
      else { return nil }
      var perOperation: Int64?
      if let value = l["per_operation"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        perOperation = amount
      }
      var total: Int64?
      if let value = l["total"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        total = amount
      }
      var perDay: Int64?
      if let value = l["per_day"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        perDay = amount
      }
      var perWeek: Int64?
      if let value = l["per_week"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        perWeek = amount
      }
      var perMonth: Int64?
      if let value = l["per_month"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        perMonth = amount
      }
      var maxOperations: Int64?
      if let value = l["max_operations"] {
        guard let count = Self.integer(value), (1...1_000_000).contains(count) else { return nil }
        maxOperations = count
      }
      var confirmAbove: Int64?
      if let value = l["confirm_above"] {
        guard let amount = Self.integer(value), amount >= 0 else { return nil }
        confirmAbove = amount
      }
      // The spec asks for at least one limit next to the currency.
      guard l.count > 1 else { return nil }
      limits = PlenipoLimitsDomain(
        currency: currency,
        perOperation: perOperation,
        total: total,
        perDay: perDay,
        perWeek: perWeek,
        perMonth: perMonth,
        maxOperations: maxOperations,
        confirmAbove: confirmAbove
      )
    }
    var accounts: [PlenipoAccountDomain] = []
    if let raw = mandate["accounts"] {
      guard let list = raw as? [Any], (1...20).contains(list.count) else { return nil }
      for entry in list {
        guard let account = Self.account(entry) else { return nil }
        accounts.append(account)
      }
      guard Set(accounts.map(\.iban)).count == accounts.count else { return nil }
    }
    var depth: Int?
    if let raw = mandate["delegation"] {
      guard let d = raw as? [String: Any], Set(d.keys) == ["max_depth"], let value = Self.integer(d["max_depth"]), value >= 0 else {
        return nil
      }
      depth = Int(value)
    }
    var principal: PlenipoLegalPrincipalDomain?
    if let raw = mandate["principal"] {
      guard
        let p = raw as? [String: Any],
        Set(p.keys).isSubset(of: ["type", "euid", "role"]),
        p["type"] as? String == "legal_person",
        let euid = p["euid"] as? String
      else { return nil }
      if p["role"] != nil && !(p["role"] is String) { return nil }
      principal = PlenipoLegalPrincipalDomain(euid: euid, role: p["role"] as? String)
    }
    var hashAlgorithms: [String] = []
    if let raw = tx["transaction_data_hashes_alg"] {
      guard let list = Self.strings(raw) else { return nil }
      hashAlgorithms = list
    }
    self.init(
      mandateId: id,
      purpose: mandate["purpose"] as? String,
      actions: actions,
      counterparties: counterparties,
      accounts: accounts,
      limits: limits,
      notBefore: nbf,
      expiresAt: exp,
      maxDelegationDepth: depth,
      legalPrincipal: principal,
      transactionDataHashAlgorithms: hashAlgorithms
    )
  }

  /// A payee account exactly as the verifier compares it: an IBAN in electronic form with a valid ISO 13616
  /// check, and a holder name without control or format characters, which could make the person read
  /// another name than the one the bank checks (docs/spec.md, section 2.3).
  private static func account(_ value: Any) -> PlenipoAccountDomain? {
    guard
      let a = value as? [String: Any],
      Set(a.keys) == ["iban", "name"],
      let iban = a["iban"] as? String, isValidIban(iban),
      let name = a["name"] as? String,
      (1...140).contains(name.utf16.count),
      !name.unicodeScalars.contains(where: { hiddenCategories.contains($0.properties.generalCategory) }),
      name.first?.isWhitespace == false, name.last?.isWhitespace == false,
      !zip(name, name.dropFirst()).contains(where: { $0.isWhitespace && $1.isWhitespace })
    else { return nil }
    return PlenipoAccountDomain(iban: iban, name: name)
  }

  private static let hiddenCategories: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]

  /// Uppercase, without spaces, and a valid ISO 13616 check (mod 97).
  static func isValidIban(_ iban: String) -> Bool {
    guard iban.range(of: "^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$", options: .regularExpression) != nil else { return false }
    var rest = 0
    for scalar in (iban.dropFirst(4) + iban.prefix(4)).unicodeScalars {
      let digits = scalar.value >= 65 ? String(scalar.value - 55) : String(Character(scalar))
      for d in digits.unicodeScalars { rest = (rest * 10 + Int(d.value - 48)) % 97 }
    }
    return rest == 1
  }

  /// An integral JSON number; booleans and fractions are refused.
  private static func integer(_ value: Any?) -> Int64? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    let integral = number.int64Value
    return number.doubleValue == Double(integral) && number.stringValue.range(of: ".") == nil ? integral : nil
  }

  private static func strings(_ value: Any?) -> [String]? {
    guard let array = value as? [Any] else { return nil }
    let strings = array.compactMap { $0 as? String }
    return strings.count == array.count ? strings : nil
  }
}
