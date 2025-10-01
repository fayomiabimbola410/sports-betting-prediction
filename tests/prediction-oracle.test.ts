import { describe, expect, it } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const wallet1 = accounts.get("wallet_1")!;
const wallet2 = accounts.get("wallet_2")!;
const wallet3 = accounts.get("wallet_3")!;

const CONTRACT_NAME = "prediction-oracle";
const MIN_BET_AMOUNT = 1000000;

describe("Sports Betting Prediction Oracle", () => {
  it("creates a market with valid parameters", () => {
    const { result } = simnet.callPublicFn(
      CONTRACT_NAME,
      "create-market",
      [
        Cl.utf8("NBA Finals 2024"),
        Cl.utf8("Which team will win the NBA Finals 2024?"),
        Cl.utf8("sports"),
        Cl.uint(1000),
        Cl.uint(1100),
        Cl.list([Cl.utf8("Lakers"), Cl.utf8("Celtics")])
      ],
      wallet1
    );

    expect(result).toBeOk(Cl.uint(1));
  });

  it("allows placing bets on market outcomes", () => {
    // First create a market
    simnet.callPublicFn(
      CONTRACT_NAME,
      "create-market",
      [
        Cl.utf8("Test Match"),
        Cl.utf8("Test description"),
        Cl.utf8("sports"),
        Cl.uint(1000),
        Cl.uint(1100),
        Cl.list([Cl.utf8("Team A"), Cl.utf8("Team B")])
      ],
      wallet1
    );

    // Place a bet
    const { result } = simnet.callPublicFn(
      CONTRACT_NAME,
      "place-bet",
      [Cl.uint(2), Cl.uint(0), Cl.uint(MIN_BET_AMOUNT * 2)],
      wallet2
    );

    expect(result).toBeOk(Cl.bool(true));
  });

  it("rejects bets below minimum amount", () => {
    // Create a market first
    simnet.callPublicFn(
      CONTRACT_NAME,
      "create-market",
      [
        Cl.utf8("Test Match 2"),
        Cl.utf8("Test description"),
        Cl.utf8("sports"),
        Cl.uint(1000),
        Cl.uint(1100),
        Cl.list([Cl.utf8("Team A"), Cl.utf8("Team B")])
      ],
      wallet1
    );

    // Try to place bet below minimum
    const { result } = simnet.callPublicFn(
      CONTRACT_NAME,
      "place-bet",
      [Cl.uint(3), Cl.uint(0), Cl.uint(MIN_BET_AMOUNT - 1)],
      wallet2
    );

    expect(result).toBeErr(Cl.uint(106)); // err-insufficient-bet
  });

  it("allows oracle registration", () => {
    const { result } = simnet.callPublicFn(
      CONTRACT_NAME,
      "register-oracle",
      [Cl.uint(5000000)], // 5 STX stake
      wallet3
    );

    expect(result).toBeOk(Cl.bool(true));
  });

  it("can query market information", () => {
    const { result } = simnet.callReadOnlyFn(
      CONTRACT_NAME,
      "get-market",
      [Cl.uint(1)],
      wallet1
    );

    expect(result).toBeSome();
  });

  it("can query platform statistics", () => {
    const { result } = simnet.callReadOnlyFn(
      CONTRACT_NAME,
      "get-platform-stats",
      [],
      wallet1
    );

    expect(result).toBeTuple();
  });
});