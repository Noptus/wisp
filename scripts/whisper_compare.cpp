// Optional offline comparison driver. See whisper_compare.py for usage.
#include <whisper.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

using Clock = std::chrono::steady_clock;
static double milliseconds(Clock::time_point t) {
    return std::chrono::duration<double, std::milli>(Clock::now() - t).count();
}

int main(int argc, char **argv) {
    auto start = Clock::now();
    auto config = whisper_context_default_params();
    config.use_gpu = true;
    config.flash_attn = true;
    std::unique_ptr<whisper_context, decltype(&whisper_free)> model(
        whisper_init_from_file_with_params("ggml-large-v3-turbo.bin", config), whisper_free);
    if (!model) return 2;
    std::cerr << "load\t" << milliseconds(start) << '\n';

    auto options = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    options.n_threads = 3;
    options.n_max_text_ctx = 128;
    options.greedy.best_of = 1;
    options.language = "en";
    options.detect_language = false;
    options.temperature = options.temperature_inc = 0;
    options.print_progress = options.print_realtime = false;
    options.print_special = options.print_timestamps = false;
    options.no_timestamps = options.single_segment = true;
    options.suppress_nst = options.suppress_blank = true;
    options.no_speech_thold = 0.60f;
    options.audio_ctx = argc > 1 ? std::stoi(argv[1]) : 0;
    options.max_tokens = 40;
    // Keep the same static prompt for all trials. No previous clip enters the decoder.
    options.no_context = options.carry_initial_prompt = true;
    options.initial_prompt = "English voice commands for macOS. Mouse controls, scroll, click, "
                             "windows, keyboard, tabs, grid, links, numbers, Safari.";

    std::string name;
    while (std::getline(std::cin, name)) {
        uint32_t length;
        if (!std::cin.read(reinterpret_cast<char*>(&length), 4) || length > 16 * 16000) return 3;
        std::vector<int16_t> pcm(length);
        if (!std::cin.read(reinterpret_cast<char*>(pcm.data()), length * 2)) return 4;

        // Pad 200 ms at both ends and apply the same bounded gain as in the original comparison.
        std::vector<float> audio(3200 + length + 3200, 0.0f);
        float peak = 0;
        for (auto sample : pcm) peak = std::max(peak, std::abs(sample / 32768.f));
        float gain = std::min(10.f, 0.82f / std::max(0.0001f, peak));
        if (gain <= 1.15f) gain = 1;
        for (size_t i = 0; i < length; ++i) audio[i + 3200] = gain * pcm[i] / 32768.f;

        start = Clock::now();
        std::string text;
        if (peak > 0.0015f) {
            if (whisper_full(model.get(), options, audio.data(), audio.size()) != 0) return 5;
            for (int i = 0; i < whisper_full_n_segments(model.get()); ++i) {
                if (whisper_full_get_segment_no_speech_prob(model.get(), i) < options.no_speech_thold)
                    text += whisper_full_get_segment_text(model.get(), i);
            }
        }
        std::cerr << "time\t" << name << '\t' << milliseconds(start) << '\n';
        std::istringstream input(text);
        std::string token;
        std::cout << "clip\t" << name << '\t';
        bool first = true;
        while (input >> token) {
            std::cout << (first ? "" : " ") << token;
            first = false;
        }
        std::cout << std::endl;
    }
    whisper_print_timings(model.get());
}
