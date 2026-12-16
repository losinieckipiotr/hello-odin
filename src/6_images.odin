package hello
import "core:log"
import rl "vendor:raylib"

when IMAGE_POC {
	load_image :: proc() {

		log.debugf("loading texture from file")

		// global_test_texture = rl.LoadTexture("resources/test_images/testcard.png")
		global_test_texture = rl.LoadTexture("resources/test_images/boots_PNG7802.png")

		rl.SetTextureFilter(global_test_texture, .BILINEAR)
	}
}
