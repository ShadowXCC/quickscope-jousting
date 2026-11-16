extends RoadPage
class_name RoadShopPage
## A shop (M22, docs/UI_FLOW.md §4.12 "The shop"): a town's smith or stable, or a road merchant's
## cart. Each piece of stock has its price, what you own is marked, rider gear is bought for a seat
## (yours, or your partner's), and on the couch each player buys from their own purse.
##
## REROLL spends a Lucky charm and rolls the stock again (decided at Start M22: it is a button).

## Where the stock is kept: the stop's key, or a town's "town.s.smith".
var place_key := ""
## [constant RoadGoods.SMITH], [constant RoadGoods.STABLE], or empty for a merchant's cart.
var shop: StringName = RoadGoods.NOWHERE
var merchant := false
## Called with (id, player, seat) to buy; returns whether it went through.
var on_buy := Callable()
var on_reroll := Callable()
var _player := 0
var _seat := RoadPack.PRIMARY


func _init() -> void:
	super._init()
	back_text = ""
	crumbs = PackedStringArray(["Single player", "The Long Road", "A shop"])


func _build() -> void:
	title = Lines.line("road_shops", String(shop) if shop != RoadGoods.NOWHERE else "merchant",
		"A Merchant's Cart")
	refresh_header()
	_body()
	TourneyPage.action("road_onward", func() -> void: press_on(), self)


func _body() -> void:
	add_road_head()
	add_text(Lines.line("road_shop_lines", String(shop) if shop != RoadGoods.NOWHERE else "merchant",
		""), &"Strong").name = "Line"
	if run.pack.purses.size() > 1:
		var payers := []
		for i in run.pack.purses.size():
			payers.append([i, "%s · %d" % [String(people[i]) if i < people.size() else "Rider %d" % (i + 1),
				run.pack.purse(i)]])
		add_row(UiKit.spinner("Paying", payers, _player, func(v: int) -> void:
			_player = v
			rebuild_rows(_body), "Whose purse"))
	if run.teams() > 1:
		add_row(UiKit.spinner("For", [[RoadPack.PRIMARY, "You, the primary"],
			[RoadPack.SECOND, RoadPage.who(run.partner_id()) if run.seat == "knight" else "Your second"]],
			_seat, func(v: String) -> void:
				_seat = v
				rebuild_rows(_body), "Rider gear is bought per seat"))
	var stock := run.stock(place_key, shop)
	if stock.is_empty():
		add_text(Lines.line("road", "sold_out", "Sold out."), &"Note")
	var bought: Array = run.pack.place(place_key).get("bought", [])
	for id: StringName in stock:
		var cost := run.price_at(place_key, id, merchant)
		var kind := RoadGoods.kind_of(id)
		var owned := kind != RoadGoods.ITEM and run.pack.owns(id, _seat)
		var sold := kind == RoadGoods.ITEM and bought.has(String(id))
		var text := "%s — %d" % [RoadGoods.name_of(id), cost]
		if owned:
			text = "%s — %s" % [RoadGoods.name_of(id), Lines.line("road", "owned", "owned")]
		elif sold:
			text = "%s — %s" % [RoadGoods.name_of(id), Lines.line("road", "bought", "bought")]
		elif kind == RoadGoods.ITEM and run.pack.count(id) > 0:
			text += "  (%d)" % run.pack.count(id)
		var help := RoadGoods.help_of(id)
		if RoadGoods.is_catch(id):
			help = Lines.line("road", "catch", "A catch: %s") % help
		var b := UiKit.button(text, func() -> void: _buy(id), help)
		b.name = "Buy_%s" % id
		b.disabled = owned or sold or not run.pack.can_pay(_player, cost)
		add_row(b)
	if run.pack.count(RoadGoods.LUCKY_CHARM) > 0 and not stock.is_empty():
		var labels := Lines.label("road_reroll")
		var r := UiKit.button("%s (%d)" % [labels[0], run.pack.count(RoadGoods.LUCKY_CHARM)], func() -> void:
			if on_reroll.is_valid():
				on_reroll.call()
			rebuild_rows(_body), labels[1])
		r.name = "Reroll"
		add_row(r)


func _buy(id: StringName) -> void:
	var ok := false
	if on_buy.is_valid():
		ok = bool(on_buy.call(id, _player, _seat))
	var s := stack()
	if s != null:
		if ok:
			s.sound.big()
		else:
			s.sound.move()
	rebuild_rows(_body)


func back() -> void:
	press_on()
