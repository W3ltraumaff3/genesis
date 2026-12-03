"""Write the Flux jobs file for the tileable material textures."""
import json, sys
STYLE = ("Painterly-realistic texture swatch for a storybook medieval village game, viewed straight down from directly above in orthographic view, "
         "evenly lit with soft diffuse light, no shadows, no vignette, no highlights from the sun, no objects, no text, uniform detail density filling the entire square frame edge to edge, warm earthy palette. ")
T = {
 "grass": "Short lush green meadow grass with tiny blades in many shades of warm yellow-green and fresh green, dense and even, a few tiny clover leaves.",
 "meadow": "Wild meadow ground cover of tall green grass with scattered tiny white daisies, yellow buttercups and small purple flowers, evenly distributed over the whole frame.",
 "dirt": "Packed brown earth with small pebbles, fine crumbs and subtle cracks, warm ochre and umber tones.",
 "path": "Compacted pale sandy-brown footpath soil with fine gravel, small pebbles and faint worn ruts, warm beige and tan tones.",
 "rock": "Weathered grey-brown rock surface with irregular cracks, small ledges and patches of pale lichen, warm grey tones.",
 "sand": "Fine pale golden sand with soft ripples and a few tiny pebbles, cream and honey tones.",
 "tilled_soil": "Freshly ploughed dark brown farmland soil with regular parallel furrows running horizontally, rich chocolate brown clods.",
 "forest_floor": "Forest ground covered with fallen brown and orange leaves, small twigs, pine needles and patches of dark green moss.",
 "cobblestone": "Rounded cobblestone pavement of irregular grey, tan and warm beige stones set tightly with dark earthy mortar gaps and a little moss between them.",
 "plaster": "Rough cream lime plaster wall surface with subtle hand-troweled variation, fine hairline cracks and faint warm ivory and light ochre mottling.",
 "timber": "Dark brown oak timber beam surface with visible vertical wood grain, small knots and weathered cracks, deep walnut tones.",
 "roof_tiles": "Overlapping terracotta clay roof tiles in neat horizontal rows, orange-red and rust tones with slight variation between tiles and a few moss spots.",
 "thatch": "Golden straw thatch roof surface of dense bundled reeds lying vertically, honey yellow and light brown tones, slightly shaggy.",
 "stone_wall": "Rustic dry-laid fieldstone wall of irregular warm grey and sandy stones of varied sizes fitted closely, with thin dark gaps.",
 "wood_planks": "Weathered horizontal wooden planks of medium honey-brown wood laid side by side, visible grain, small knots, thin dark gaps between planks.",
 "bark": "Rough deep furrowed oak tree bark, vertical ridges in dark brown with grey-green lichen patches.",
}
jobs = [{"name": f"tex_{k}", "prompt": STYLE + v, "seeds": [1], "width": 1024, "height": 1024} for k, v in T.items()]
json.dump(jobs, open(sys.argv[1], "w"), indent=1)
