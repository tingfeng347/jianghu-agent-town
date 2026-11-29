extends RefCounted

const PLACES := {
	"huashan": ["华山之巅", "驿站 · 登华山"],
	"jueqing_valley": ["绝情谷", "谷道 · 绝情谷"],
	"xiangyang": ["襄阳城", "官道 · 赴襄阳"],
	"peach_island": ["桃花岛", "渡口 · 桃花岛"],
}
# name, location, position, interaction id, interaction label
const PEOPLE := {
	"hong": ["洪七公", "huashan", Vector2(445, 389), "watch_duel", "观摩前辈出招"],
	"ouyang": ["欧阳锋", "huashan", Vector2(667, 404), "show_form", "代演方才看到的一式"],
	"valley_guest": ["受伤的旅人", "jueqing_valley", Vector2(418, 460), "help_traveler", "扶旅人离开情花径"],
	"gongsun": ["公孙绿萼", "jueqing_valley", Vector2(676, 406), "ask_herbs", "询问绕开情花的路"],
	"guzhu": ["公孙止", "jueqing_valley", Vector2(512, 335), "", ""],
	"guo": ["郭靖", "xiangyang", Vector2(425, 404), "take_medicine", "领药箱"],
	"huang": ["黄蓉", "xiangyang", Vector2(692, 406), "deliver_medicine", "交药箱"],
	"boatman": ["艄公", "peach_island", Vector2(433, 425), "read_landmark", "向艄公问路并记下地标"],
	"yaoshi": ["黄药师", "peach_island", Vector2(704, 405), "explain_path", "说出如何循地标穿过桃林"],
	"porter": ["脚夫", "market", Vector2(414, 429), "take_errand", "接下寻找货单的委托"],
	"merchant": ["行商", "market", Vector2(568, 424), "report_errand", "把找到的货单交还行商"],
}
# location, position, road sign
const LANDMARKS := {
	"valley_gate": ["jueqing_valley", Vector2(784, 461), "内院外 · 药径"],
	"find_manifest": ["market", Vector2(604, 487), "翻查货架"],
	"inspect_medicine": ["xiangyang", Vector2(551, 492), "医棚点验"],
	"read_stele": ["peach_island", Vector2(561, 470), "查看刻石"],
}
const MARKET_RETURN := Vector2(125, 536)
const MARKET_ROUTES := {
	"huashan": Vector2(125, 397),
	"jueqing_valley": Vector2(292, 347),
	"xiangyang": Vector2(523, 553),
	"peach_island": Vector2(875, 548),
}
# Return from each destination on the street side of its sign.
const MARKET_ARRIVALS := {
	"huashan": Vector2(205, 418),
	"jueqing_valley": Vector2(316, 419),
	"xiangyang": Vector2(523, 478),
	"peach_island": Vector2(799, 526),
}
const RETURN_POINT := Vector2(235, 514)
