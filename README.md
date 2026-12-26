# AutoStoneTrade

A World of Warcraft Forever (Interface 16001) addon. When another player opens a
trade with you, it puts your best Healthstone into the first trade slot. When
they add an item, it reacts as you chose. It never accepts the trade: you press
Trade yourself.

## Commands

- `/ast on` / `/ast off` – enable or disable.
- `/ast mode remove` – (default) take the stone back out into its bag slot; the trade stays open.
- `/ast mode keep` – leave the stone in the trade.
- `/ast` – show the current setting.

The same two settings are in Options > AddOns > AutoStoneTrade.

Settings are saved in `AutoStoneTradeDB`. Trades you start yourself, trades in
combat, with a busy cursor or with items already offered are left alone.

## Development

`lua5.1 tests/run.lua AutoStoneTrade/AutoStoneTrade.lua` runs a stub model of the
bags, cursor and trade window. It checks the addon's logic, not the live client.

MIT licensed.
