package hello

import "core:fmt"
import "core:log"
import "core:math/rand"
import "core:os"
import "core:sync/chan"
import "core:thread"
import time "core:time"

Add_Task_Data :: struct {
	in_number_a: int,
	in_number_b: int,
}

Add_Result_Data :: struct {
	out_results: int,
}

worker_fn :: proc(
	task_channel: chan.Chan(Add_Task_Data, .Recv),
	result_channel: chan.Chan(Add_Result_Data, .Send),
) {
	// TODO: what allocator is used here
	for {
		data, recv_opened := chan.recv(task_channel)
		if !recv_opened {
			break
		}

		fmt.print("worker: slepping for 1s...\n")
		time.sleep(time.Second)
		result := Add_Result_Data{data.in_number_a + data.in_number_b}

		send_opened := chan.send(result_channel, result)
		if !send_opened {
			break
		}
	}

	fmt.print("worker: done\n")
}

start_worker :: proc(
) -> (
	^thread.Thread,
	chan.Chan(Add_Task_Data, .Send),
	chan.Chan(Add_Result_Data, .Recv),
) {
	// TODO: does provided allocator must be thread safe?
	task_channel, task_channel_err := chan.create(chan.Chan(Add_Task_Data), context.allocator)
	if task_channel_err != .None {
		log.errorf("Failed to create channel: %v", task_channel_err)
		os.exit(1)
	}

	// TODO: does provided allocator must be thread safe?
	result_channel, result_channel_error := chan.create(
		chan.Chan(Add_Result_Data),
		context.allocator,
	)
	if result_channel_error != .None {
		log.errorf("Failed to create channel: %v", result_channel_error)
		os.exit(1)
	}

	fmt.printfln("Starting worker")
	thread := thread.create_and_start_with_poly_data2(
		chan.as_recv(task_channel),
		chan.as_send(result_channel),
		worker_fn,
	)

	return thread, chan.as_send(task_channel), chan.as_recv(result_channel)
}

destroy_worker :: proc(
	worker: ^thread.Thread,
	task_channel: chan.Chan(Add_Task_Data, .Send),
	result_channel: chan.Chan(Add_Result_Data, .Recv),
) {
	thread.destroy(worker)
	chan.destroy(task_channel)
	chan.destroy(result_channel)
}

wait_for_worker :: proc(
	worker: ^thread.Thread,
	task_channel: chan.Chan(Add_Task_Data, .Send),
	result_channel: chan.Chan(Add_Result_Data, .Recv),
) {
	fmt.printfln("Sending data to channel")

	task_data := Add_Task_Data {
		in_number_a = int(rand.int31_max(100)),
		in_number_b = int(rand.int31_max(100)),
	}

	success := chan.send(task_channel, task_data)
	if !success {
		log.error("failed to send, channel may be closed.")
		os.exit(1)
	}

	fmt.printfln("Main thread sleeping for 10s")
	time.sleep(time.Second * 10)

	result, ok := chan.try_recv(result_channel)
	if ok {
		fmt.printfln(
			" %v + %v = %v",
			task_data.in_number_a,
			task_data.in_number_b,
			result.out_results,
		)
	} else {
		fmt.printfln("NO RESULT !!!")
	}

	fmt.printfln("Closing channel")
	chan.close(task_channel)
	chan.close(result_channel)
}
