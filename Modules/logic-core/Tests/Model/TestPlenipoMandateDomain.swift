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
import XCTest
@testable import logic_core

final class TestPlenipoMandateDomain: XCTestCase {

  private func data(_ mandate: String, extra: String = "") -> Data {
    Data(#"{"type":"plenipo_mandate","credential_ids":["pid"],"transaction_data_hashes_alg":["sha-256"]\#(extra),"mandate":\#(mandate)}"#.utf8)
  }

  private let base = #""v":"0.1","id":"x","agent":{"jwk":{}},"actions":["a"],"nbf":1,"exp":2"#

  func testMapsEveryField() {
    let mandate = #"""
    {"v":"0.1","id":"6f1c","agent":{"jwk":{"kty":"EC"}},"actions":["payments.transfer","accounts.read"],
     "counterparties":["lumen-energia.example"],"limits":{"currency":"EUR","per_operation":15000,"total":40000},
     "nbf":1763000000,"exp":1765592000,"delegation":{"max_depth":1},"purpose":"Pay the electricity bill",
     "status":{"status_list":{"uri":"https://p.example/s","idx":3}},
     "principal":{"type":"legal_person","euid":"IT.CCIAA.RM123","role":"director"}}
    """#
    XCTAssertEqual(
      PlenipoMandateDomain(jsonData: data(mandate)),
      PlenipoMandateDomain(
        mandateId: "6f1c",
        purpose: "Pay the electricity bill",
        actions: ["payments.transfer", "accounts.read"],
        counterparties: ["lumen-energia.example"],
        limits: .init(currency: "EUR", perOperation: 15000, total: 40000),
        notBefore: 1763000000,
        expiresAt: 1765592000,
        maxDelegationDepth: 1,
        legalPrincipal: .init(euid: "IT.CCIAA.RM123", role: "director"),
        transactionDataHashAlgorithms: ["sha-256"]
      )
    )
  }

  func testMinimalMandateAllowsAnyCounterpartyAndNoDelegation() {
    let mapped = PlenipoMandateDomain(jsonData: data("{\(base)}"))
    XCTAssertEqual(mapped?.counterparties, [])
    XCTAssertNil(mapped?.limits)
    XCTAssertNil(mapped?.maxDelegationDepth)
  }

  func testDeclinesWhatItCannotShowInFull() {
    let refused = [
      data("{\(base),\"scope_extra\":true}"),
      data("{\(base)}", extra: #","note":"x""#),
      data(#"{\#(base),"limits":{"currency":"EUR","daily":5}}"#),
      data(#"{\#(base),"limits":{"currency":"EUR","total":"5"}}"#),
      data(#"{\#(base),"limits":{"currency":"EUR","total":-5}}"#),
      data(#"{\#(base),"limits":{"currency":"EUR","total":true}}"#),
      data(#"{\#(base),"counterparties":[]}"#),
      data(#"{"v":"0.2","id":"x","agent":{},"actions":["a"],"nbf":1,"exp":2}"#),
      data(#"{"v":1,"id":"x","agent":{},"actions":["a"],"nbf":1,"exp":2}"#),
      data(#"{"v":"0.1","id":"x","agent":{},"actions":[],"nbf":1,"exp":2}"#),
      data(#"{"v":"0.1","id":"x","agent":{},"actions":["a"],"nbf":5,"exp":2}"#),
      data(#"{"v":"0.1","id":"x","agent":{},"actions":["a"],"nbf":1.5,"exp":2}"#),
      Data(#"{"type":"qes_approval"}"#.utf8),
    ]
    for json in refused {
      XCTAssertNil(PlenipoMandateDomain(jsonData: json), String(decoding: json, as: UTF8.self))
    }
  }

  func testMapsLimitsPerDayWeekAndMonth() {
    func limits(_ json: String) -> PlenipoLimitsDomain? {
      PlenipoMandateDomain(jsonData: data(
        #"{"v":"0.1","id":"m-0.15","agent":{"jwk":{}},"actions":["payments.transfer"],"limits":\#(json),"nbf":1,"exp":2}"#
      ))?.limits
    }
    XCTAssertEqual(
      limits(#"{"currency":"EUR","total":27000,"per_day":5000,"per_week":7000,"per_month":9000}"#),
      .init(currency: "EUR", perOperation: nil, total: 27000, perDay: 5000, perWeek: 7000, perMonth: 9000)
    )
    XCTAssertEqual(limits(#"{"currency":"EUR","per_month":9000}"#)?.perMonth, 9000)
    XCTAssertNil(limits(#"{"currency":"EUR","per_month":-1}"#))
    XCTAssertNil(limits(#"{"currency":"EUR","per_day":"5000"}"#))
    // A period the specification does not define is declined, not left out of the screen.
    XCTAssertNil(limits(#"{"currency":"EUR","per_month":9000,"per_year":90000}"#))
  }

  func testMapsPayeeAccountsNumberOfPaymentsAndConfirmationThreshold() {
    let mandate = #"""
    {"v":"0.1","id":"m-0.11","agent":{"jwk":{}},"actions":["payments.transfer"],"counterparties":["lumen-energia.example"],
     "accounts":[{"iban":"IT60X0542811101000000123456","name":"Lumen Energia S.p.A."}],
     "limits":{"currency":"EUR","per_operation":15000,"total":40000,"max_operations":3,"confirm_above":5000},
     "nbf":1,"exp":2}
    """#
    let mapped = PlenipoMandateDomain(jsonData: data(mandate))
    XCTAssertEqual(mapped?.accounts, [.init(iban: "IT60X0542811101000000123456", name: "Lumen Energia S.p.A.")])
    XCTAssertEqual(
      mapped?.limits,
      .init(currency: "EUR", perOperation: 15000, total: 40000, maxOperations: 3, confirmAbove: 5000)
    )
  }

  /// The one-time mandate of docs/spec.md section 6.2, as createPaymentConfirmation builds it.
  func testShowsTheWalletConfirmationOfOnePayment() {
    let mandate = #"""
    {"v":"0.1","id":"c0nf1rm-1","agent":{"jwk":{}},"actions":["payments.transfer"],"counterparties":["acquaviva.example"],
     "accounts":[{"iban":"IT60X0542811101000000123456","name":"Acquaviva S.r.l."}],
     "limits":{"currency":"EUR","per_operation":18000,"total":18000,"max_operations":1},
     "nbf":1,"exp":301,"purpose":"Confirm one payment of 180.00 EUR to acquaviva.example"}
    """#
    XCTAssertEqual(PlenipoMandateDomain(jsonData: data(mandate))?.limits?.maxOperations, 1)
  }

  func testDeclinesAPayeeAccountTheBankWouldNotCompareAsShown() {
    let good = #"{"iban":"IT60X0542811101000000123456","name":"Lumen"}"#
    func with(_ accounts: String, _ limits: String = "") -> Data {
      data(#"{\#(base),"accounts":\#(accounts)\#(limits)}"#)
    }
    let refused = [
      with("[]"),
      with(#"[{"iban":"IT61X0542811101000000123456","name":"Lumen"}]"#),
      with(#"[{"iban":"IT60 X054 2811 1010 0000 0123 456","name":"Lumen"}]"#),
      with(#"[{"iban":"it60x0542811101000000123456","name":"Lumen"}]"#),
      with(#"[{"iban":"IT60X0542811101000000123456","name":"Lumen‮anigre"}]"#),
      with(#"[{"iban":"IT60X0542811101000000123456","name":"Lu​men"}]"#),
      with(#"[{"iban":"IT60X0542811101000000123456","name":" Lumen"}]"#),
      with(#"[{"iban":"IT60X0542811101000000123456","name":""}]"#),
      with(#"[{"iban":"IT60X0542811101000000123456","name":"Lumen","bic":"X"}]"#),
      with("[\(good),\(good)]"),
      with("[\(good)]", #","limits":{"currency":"EUR","max_operations":0}"#),
      with("[\(good)]", #","limits":{"currency":"EUR","max_operations":1000001}"#),
      with("[\(good)]", #","limits":{"currency":"EUR","confirm_above":-1}"#),
      with("[\(good)]", #","limits":{"currency":"EUR"}"#),
    ]
    for json in refused {
      XCTAssertNil(PlenipoMandateDomain(jsonData: json), String(decoding: json, as: UTF8.self))
    }
    XCTAssertNotNil(PlenipoMandateDomain(jsonData: with("[\(good)]")))
  }

  func testChecksTheIbanAsIso13616Does() {
    XCTAssertTrue(PlenipoMandateDomain.isValidIban("IT60X0542811101000000123456"))
    XCTAssertTrue(PlenipoMandateDomain.isValidIban("DE89370400440532013000"))
    XCTAssertFalse(PlenipoMandateDomain.isValidIban("DE89370400440532013001"))
  }
}
