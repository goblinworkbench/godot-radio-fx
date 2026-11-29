# SPDX-License-Identifier: MIT
"""Synthetic negative controls for WAV, spectral and capture-integrity gates."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
import wave

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import analyze_captures as analysis


class AudioAnalysisTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.rate = 48000
        self.time = np.arange(self.rate) / self.rate

    def tone(self, hz):
        return 0.1 * np.sin(2 * np.pi * hz * self.time)

    def write(self, name, data, channels=1, width=2):
        path = self.root / name
        with wave.open(str(path), 'wb') as wav:
            wav.setnchannels(channels)
            wav.setsampwidth(width)
            wav.setframerate(self.rate)
            if width == 2:
                raw = (data * 32767).astype('<i2').tobytes()
            else:
                raw = bytes([128] * data.size)
            wav.writeframes(raw)
        return path

    def manifest(self):
        # Every file exists, even when the test changes a single diagnostic.
        # A nonzero constant is sufficient here; spectral tests use tones below.
        frames = np.full(self.rate, 0.05)
        entries = []
        for name in sorted(analysis.EXPECTED_FILES):
            self.write(name, frames)
            entries.append({'file': name, 'ok': True, 'frames': self.rate, 'seconds': 1.0,
                            'peak': 0.05, 'silent': False, 'generator_skips': 0,
                            'probe': name.endswith('_probe.wav'),
                            'parameters': {'mode': name.split('_', 1)[0].upper()},
                            'discarded_capture_frames': 0})
        return {'godot': '4.5.1-stable (official)', 'mix_rate': self.rate, 'captures': entries}

    def validate(self, manifest):
        (self.root / 'capture_manifest.json').write_text(json.dumps(manifest))
        return analysis.validate_captures(self.root)

    def test_pcm16_mono_roundtrip_and_frequency_measurement(self):
        rate, signal = analysis.read_wav(self.write('tone.wav', self.tone(1200)))
        peak, fraction = analysis.tone_fraction(signal, rate, 1200)
        self.assertLess(abs(peak - 1200), 8)
        self.assertGreater(fraction, 0.99)

    def test_unshifted_tone_does_not_pass_a_shifted_expectation(self):
        peak, fraction = analysis.tone_fraction(self.tone(1000), self.rate, 1200)
        self.assertGreater(abs(peak - 1200), 100)
        self.assertLess(fraction, 0.001)

    def test_broadband_noise_does_not_pass_tonal_concentration(self):
        noise = np.random.default_rng(1937).uniform(-0.1, 0.1, self.rate)
        _, fraction = analysis.tone_fraction(noise, self.rate, 900)
        self.assertLess(fraction, 0.02)

    def test_stereo_and_non_pcm16_files_are_rejected(self):
        for channels, width in [(2, 2), (1, 1)]:
            with self.subTest(channels=channels, width=width), self.assertRaises(ValueError):
                analysis.read_wav(self.write('bad.wav', self.tone(1000), channels, width))

    def test_empty_wave_and_too_short_spectrum_are_rejected(self):
        with self.assertRaises(ValueError):
            analysis.read_wav(self.write('empty.wav', np.array([])))
        with self.assertRaisesRegex(ValueError, '8192'):
            analysis.psd(np.zeros(8000), self.rate)

    def test_truncated_wav_payload_is_rejected(self):
        path = self.write('truncated.wav', self.tone(1000))
        path.write_bytes(path.read_bytes()[:-100])
        with self.assertRaisesRegex(ValueError, 'truncated WAV'):
            analysis.read_wav(path)

    def test_nonfinite_spectrum_and_silent_tone_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'finite'):
            analysis.psd(np.full(8192, np.nan), self.rate)
        with self.assertRaisesRegex(ValueError, 'silent'):
            analysis.tone_fraction(np.zeros(self.rate), self.rate, 900)

    def test_complete_capture_inventory_is_accepted(self):
        self.assertEqual(len(self.validate(self.manifest())['captures']), 32)

    def test_missing_and_duplicate_captures_are_rejected(self):
        manifest = self.manifest()
        missing = manifest['captures'].pop()
        with self.assertRaisesRegex(ValueError, 'inventory'):
            self.validate(manifest)
        manifest['captures'].append(manifest['captures'][0])
        with self.assertRaisesRegex(ValueError, 'duplicate'):
            self.validate(manifest)

    def test_manifest_cannot_claim_success_despite_lost_audio(self):
        manifest = self.manifest()
        for field in ['generator_skips', 'discarded_capture_frames']:
            with self.subTest(field=field), self.assertRaises(ValueError):
                manifest['captures'][0][field] = 1
                self.validate(manifest)
            manifest['captures'][0][field] = 0

    def test_wrong_rate_frame_count_and_peak_are_rejected(self):
        manifest = self.manifest()
        for field, value in [('frames', 100), ('seconds', 2.0), ('peak', 0.8)]:
            old = manifest['captures'][0][field]
            manifest['captures'][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.validate(manifest)
            manifest['captures'][0][field] = old
        manifest['mix_rate'] = 44100
        with self.assertRaises(ValueError):
            self.validate(manifest)

    def test_stale_engine_and_path_traversal_are_rejected(self):
        manifest = self.manifest()
        manifest['godot'] = '4.4.1-stable (official)'
        with self.assertRaises(ValueError):
            self.validate(manifest)
        manifest['godot'] = '4.5.1-stable (official)'
        manifest['captures'][0]['file'] = '../outside.wav'
        with self.assertRaisesRegex(ValueError, 'inventory'):
            self.validate(manifest)

    def test_false_silence_and_clipping_are_rejected(self):
        manifest = self.manifest()
        manifest['captures'][0]['silent'] = True
        with self.assertRaisesRegex(ValueError, 'expected silence'):
            self.validate(manifest)
        manifest['captures'][0]['silent'] = False
        self.write(manifest['captures'][0]['file'], np.ones(self.rate))
        with self.assertRaisesRegex(ValueError, 'clipping'):
            self.validate(manifest)

    def test_probe_flags_cannot_skip_spectral_checks(self):
        manifest = self.manifest()
        probe = next(item for item in manifest['captures'] if item['file'] == 'fm_probe.wav')
        probe['probe'] = False
        with self.assertRaisesRegex(ValueError, 'probe classification'):
            self.validate(manifest)

    def test_mode_labels_cannot_omit_fm_coverage(self):
        manifest = self.manifest()
        probe = next(item for item in manifest['captures'] if item['file'] == 'fm_probe.wav')
        probe['parameters']['mode'] = 'AM'
        with self.assertRaisesRegex(ValueError, 'wrong mode'):
            self.validate(manifest)


if __name__ == '__main__':
    unittest.main()
