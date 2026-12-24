package hello

import "base:runtime"
import "core:log"
import "core:mem"
import tlsf "core:mem/tlsf"
import "core:os"
import "core:strings"
import "core:sync/chan"
import "core:thread"

CHANNELS_LEN :: 10

Task :: union {
	ReadDirectoryTask,
	LoadJpegTask,
	LoadPngTask,
	LoadHeicTask,
}

Result :: union {
	ReadDirectoryResult,
	LoadJpegResult,
	LoadPngResult,
	LoadHeicResult,
}

ReadDirectoryTask :: struct {
	path: string,
	side: PanelSide,
}

ReadDirectoryResult :: struct {
	path:      string,
	files:     [dynamic]FileEntry,
	side:      PanelSide,
	// allocator that should be used to free files array
	allocator: mem.Allocator `json:"-"`,
}

LoadJpegTask :: struct {
	path: string,
}

LoadJpegResult :: struct {
	jpeg_image: JpegImage,
}

LoadPngTask :: struct {
	path: string,
}

LoadPngResult :: struct {
	png_image: PngImage,
}

LoadHeicTask :: struct {
	path: string,
}

LoadHeicResult :: struct {
	heic_image: HeicImage,
}

Worker :: struct {
	allocator:         mem.Allocator,
	control_allocator: tlsf.Allocator,
	backing_allocator: runtime.Allocator,
	// TODO: no tracking in release build
	track:             mem.Tracking_Allocator,
	logger:            runtime.Logger,
	// should not me accessed by worker_fn
	worker_thread:     ^thread.Thread,
	task_channel:      chan.Chan(Task, .Both),
	result_channel:    chan.Chan(Result, .Both),
}

worker_fn :: proc(worker: ^Worker) {
	context.allocator = worker.allocator
	context.logger = worker.logger

	log.debug("worker start")

	task_channel := chan.as_recv(worker.task_channel)
	result_channel := chan.as_send(worker.result_channel)

	for {
		data, recv_opened := chan.recv(task_channel)
		if !recv_opened {
			log.debug("task_channel closed")
			break
		}

		channel_opened := true
		switch v in data {
		case ReadDirectoryTask:
			channel_opened = handle_read_dir(v, result_channel)
		case LoadJpegTask:
			channel_opened = handle_jpeg(v, result_channel)
		case LoadPngTask:
			channel_opened = handle_png(v, result_channel)
		case LoadHeicTask:
			channel_opened = handle_heic(v, result_channel)
		}

		if !channel_opened {
			break
		}

		free_all(context.temp_allocator)
	}

	log.debug("worker end")
	return

	// returns channel's "opened" value
	// - `true` sending message was succesfull
	// - `false` channel is closed
	handle_read_dir :: proc(
		data: ReadDirectoryTask,
		result_channel: chan.Chan(Result, .Send),
	) -> bool {
		log.debugf("handling ReadDirectoryTask task %v", data.path)
		defer delete(data.path)

		files, ok := load_directory_on_worker(data.path)
		if !ok {
			// TODO: send failure?
			// assume channel is not closed but do not send result for now
			delete(files)
			return true
		}

		new_path := strings.clone_from(data.path)
		result := ReadDirectoryResult{new_path, files, data.side, context.allocator}

		ok_send := chan.try_send(result_channel, result)
		if !ok_send {
			if chan.is_closed(result_channel) {
				// TODO: memory leak, destory data we failed to send
				return false
			} else {
				log.errorf("Failed to send result")
				os.exit(1)
			}
		}

		return true
	}

	// returns channel's "opened" value
	// - `true` sending message was succesfull
	// - `false` channel is closed
	handle_jpeg :: proc(data: LoadJpegTask, result_channel: chan.Chan(Result, .Send)) -> bool {
		log.debugf("handling LoadJpegTask task %v", data.path)
		defer delete(data.path)

		image, ok := load_jpeg_from_worker_thread(data.path)
		if !ok {
			// TODO: send failure?
			// assume channel is not closed but do not send result for now
			return true
		}

		ok_send := chan.try_send(result_channel, {image})
		if !ok_send {
			if chan.is_closed(result_channel) {
				// TODO: memory leak, destory data we failed to send
				return false
			} else {
				log.errorf("Failed to send result")
				os.exit(1)
			}
		}

		return true
	}

	handle_png :: proc(data: LoadPngTask, result_channel: chan.Chan(Result, .Send)) -> bool {
		log.debugf("handling LoadPngTask task %v", data.path)
		defer delete(data.path)

		image, ok := load_png_from_worker_thread(data.path)
		if !ok {
			// TODO: send failure?
			// assume channel is not closed but do not send result for now
			return true
		}

		ok_send := chan.try_send(result_channel, {image})
		if !ok_send {
			if chan.is_closed(result_channel) {
				// TODO: memory leak, destory data we failed to send
				return false
			} else {
				log.errorf("Failed to send result")
				os.exit(1)
			}
		}

		return true
	}

	handle_heic :: proc(data: LoadHeicTask, result_channel: chan.Chan(Result, .Send)) -> bool {
		log.debugf("handling LoadHeicTask task %v", data.path)
		defer delete(data.path)

		image, ok := load_heic_form_worker_thread(data.path)
		if !ok {
			// TODO: send failure?
			// assume channel is not closed but do not send result for now
			return true
		}

		ok_send := chan.try_send(result_channel, {image})
		if !ok_send {
			if chan.is_closed(result_channel) {
				// TODO: memory leak, destory data we failed to send
				return false
			} else {
				log.errorf("Failed to send result")
				os.exit(1)
			}
		}

		return true
	}
}

start_worker :: proc(worker: ^Worker) {
	task_channel, task_channel_err := chan.create(chan.Chan(Task), CHANNELS_LEN, context.allocator)
	if task_channel_err != .None {
		log.errorf("failed to create channel: %v", task_channel_err)
		os.exit(1)
	}

	result_channel, result_channel_error := chan.create(
		chan.Chan(Result),
		CHANNELS_LEN,
		context.allocator,
	)
	if result_channel_error != .None {
		log.errorf("failed to create channel: %v", result_channel_error)
		os.exit(1)
	}


	MEGA_BYTE :: 1024 * 1024
	initial_pool_size :: 256 * MEGA_BYTE
	new_pool_size := 512 * MEGA_BYTE

	tlsf_err := tlsf.init_from_allocator(
		&worker.control_allocator,
		runtime.heap_allocator(),
		initial_pool_size,
		new_pool_size,
	)
	ensure(tlsf_err == nil)
	worker.backing_allocator = tlsf.allocator(&worker.control_allocator)

	mem.tracking_allocator_init(&worker.track, worker.backing_allocator)
	worker.allocator = mem.tracking_allocator(&worker.track)

	worker.logger = context.logger
	worker.task_channel = task_channel
	worker.result_channel = result_channel

	log.debug("starting worker")
	worker.worker_thread = thread.create_and_start_with_poly_data(worker, worker_fn)
}

destroy_worker :: proc(worker: ^Worker) {
	chan.close(worker.task_channel)
	chan.close(worker.result_channel)

	thread.destroy(worker.worker_thread)

	chan.destroy(worker.task_channel)
	chan.destroy(worker.result_channel)

	for _, leak in worker.track.allocation_map {
		log.errorf("%v leaked %m at %p", leak.location, leak.size, leak.memory)
	}

	mem.tracking_allocator_destroy(&worker.track)
	tlsf.destroy(&worker.control_allocator)
}

worker_push_load_jpeg :: proc(worker: ^Worker, path_to_open: string) {
	task_data := LoadJpegTask {
		path = strings.clone(path_to_open, worker.allocator),
	}

	success := chan.try_send(worker.task_channel, task_data)
	if !success {
		// TODO: just ignore this for now
		log.warn("failed to send, worker is busy?")
		// worker does not got it so we need to free this
		delete(task_data.path, worker.allocator)
	}
}

worker_push_load_png :: proc(worker: ^Worker, path_to_open: string) {
	task_data := LoadPngTask {
		path = strings.clone(path_to_open, worker.allocator),
	}

	success := chan.try_send(worker.task_channel, task_data)
	if !success {
		// TODO: just ignore this for now
		log.warn("failed to send, worker is busy?")
		// worker does not got it so we need to free this
		delete(task_data.path, worker.allocator)
	}
}

worker_push_load_heic :: proc(worker: ^Worker, path_to_open: string) {
	task_data := LoadHeicTask {
		path = strings.clone(path_to_open, worker.allocator),
	}

	success := chan.try_send(worker.task_channel, task_data)
	if !success {
		// TODO: just ignore this for now
		log.warn("failed to send, worker is busy?")
		// worker does not got it so we need to free this
		delete(task_data.path, worker.allocator)
	}
}

worker_push_read_directory :: proc(worker: ^Worker, path_to_read: string, side: PanelSide) {
	task_data := ReadDirectoryTask {
		path = strings.clone(path_to_read, worker.allocator),
		side = side,
	}

	success := chan.try_send(worker.task_channel, task_data)
	if !success {
		// TODO: just ignore this for now
		log.warn("failed to send, worker is busy?")
		// worker does not got it so we need to free this
		delete(task_data.path, worker.allocator)
	}
}

worker_get_result :: proc(worker: ^Worker) -> (Result, bool) {
	return chan.try_recv(worker.result_channel)
}
