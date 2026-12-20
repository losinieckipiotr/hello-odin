package hello

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:strings"
import "core:sync/chan"
import "core:thread"
import rl "vendor:raylib"

CHANNELS_LEN :: 10

Task_Data :: union {
	NoneTaskData,
	LoadJpegTaskData,
}

Task_Result :: union {
	LoadJpegResult,
}

NoneTaskData :: struct {}

LoadJpegTaskData :: struct {
	path:      string,
	allocator: mem.Allocator,
	logger:    runtime.Logger,
}

LoadJpegResult :: struct {
	image: rl.Image,
}

Worker :: struct {
	worker:         ^thread.Thread,
	task_channel:   chan.Chan(Task_Data, .Send),
	result_channel: chan.Chan(Task_Result, .Recv),
}

worker_fn :: proc(
	task_channel: chan.Chan(Task_Data, .Recv),
	result_channel: chan.Chan(Task_Result, .Send),
) {
	// TODO: what allocator is used here
	for {
		data, recv_opened := chan.recv(task_channel)
		if !recv_opened {
			// TODO: use logger
			fmt.printfln("task_channel closed")
			break
		}

		opened := true
		switch v in data {
		case NoneTaskData:
			// TODO
			fmt.printfln("Nothing to do")
		case LoadJpegTaskData:
			opened = handle_jpeg(v, result_channel)
		}

		if !opened {
			break
		}
	}

	// TODO: use logger
	fmt.printfln("worker done")
	return

	// returns channel's "opened" value
	// - `true` sending message was succesfull
	// - `false` channel is closed
	handle_jpeg :: proc(
		data: LoadJpegTaskData,
		result_channel: chan.Chan(Task_Result, .Send),
	) -> bool {
		context.allocator = data.allocator
		context.logger = data.logger

		log.debugf("handling jpeg task %v", data.path)
		defer delete(data.path)

		image, ok := load_jpeg_2(data.path)
		if !ok {
			// TODO: send failure?
			// assume channel is not closed but do not send result for now
			return true
		}

		ok_send := chan.try_send(result_channel, {image})
		if !ok_send {
			if chan.is_closed(result_channel) {
				return false
			} else {
				log.errorf("Failed to send result")
				os.exit(1)
			}
		}

		return true
	}
}

start_worker :: proc() -> Worker {
	// TODO: does provided allocator must be thread safe?
	task_channel, task_channel_err := chan.create(
		chan.Chan(Task_Data),
		CHANNELS_LEN,
		context.allocator,
	)
	if task_channel_err != .None {
		log.errorf("Failed to create channel: %v", task_channel_err)
		os.exit(1)
	}

	// TODO: does provided allocator must be thread safe?
	result_channel, result_channel_error := chan.create(
		chan.Chan(Task_Result),
		CHANNELS_LEN,
		context.allocator,
	)
	if result_channel_error != .None {
		log.errorf("Failed to create channel: %v", result_channel_error)
		os.exit(1)
	}

	log.debug("starting worker")
	thread := thread.create_and_start_with_poly_data2(
		chan.as_recv(task_channel),
		chan.as_send(result_channel),
		worker_fn,
	)

	return {thread, chan.as_send(task_channel), chan.as_recv(result_channel)}
}

destroy_worker :: proc(worker: ^Worker) {
	chan.close(worker.task_channel)
	chan.close(worker.result_channel)

	thread.destroy(worker.worker)

	chan.destroy(worker.task_channel)
	chan.destroy(worker.result_channel)
}

worker_push_load_jpeg :: proc(worker: ^Worker, path_to_open: string) {
	log.debug("Sending data to channel")

	// TODO: add tracking for this allocator
	task_allocator := runtime.heap_allocator()

	task_data := LoadJpegTaskData {
		path      = strings.clone(path_to_open, task_allocator),
		allocator = task_allocator,
		logger    = context.logger,
	}

	// TODO: this is BLOCKING !!!
	success := chan.try_send(worker.task_channel, task_data)
	if !success {
		log.warn("failed to send, worker is busy?")
		// just ignore this for now
		delete(task_data.path, task_allocator)
	}
}

worker_get_result :: proc(worker: ^Worker) -> (Task_Result, bool) {
	return chan.try_recv(worker.result_channel)
}
