//! How ElevenLabs transcribes one socket: what the app puts in its address, beside the token and the words of the
//! dictionary. Decided here, so that changing it needs no new app. Never a host: where the voice goes is written in the app.

use serde::Deserialize;

use crate::usage::record::Stream;

/// The parameters of `/v1/speech-to-text/realtime`, as `[name, value]` once in JSON.
/// Doc: https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
pub type Settings = Vec<(&'static str, String)>;

/// An ISO 639 code, « fr » or « fra ».
#[derive(Debug, Deserialize)]
#[serde(try_from = "String")]
pub struct Language(String);

impl TryFrom<String> for Language {
    type Error = &'static str;

    fn try_from(code: String) -> Result<Self, Self::Error> {
        let is_one = matches!(code.len(), 2 | 3) && code.bytes().all(|letter| letter.is_ascii_lowercase());
        if is_one {
            Ok(Self(code))
        } else {
            Err("not a language code")
        }
    }
}

/// Without a language, ElevenLabs finds it. `removes_fillers`: hesitations and false starts go there, when no text model
/// comes after.
pub fn settings(stream: Stream, language: Option<Language>, removes_fillers: bool) -> Settings {
    let mut settings = vec![
        ("model_id", "scribe_v3_live".to_owned()),
        ("audio_format", "pcm_16000".to_owned()),
    ];
    settings.extend(language.map(|Language(code)| ("language_code", code)));
    if removes_fillers {
        settings.push(("no_verbatim", "true".to_owned()));
    }
    // Une dictée se découpe à la main, au relâchement de la touche ; une réunion, aux silences.
    let of_stream: &[_] = match stream {
        Stream::Dictation => &[],
        Stream::MeetingMic => &[("commit_strategy", "vad"), ("include_timestamps", "true")],
        Stream::MeetingSystem => &[("commit_strategy", "vad"), ("diarize", "true")],
    };
    settings.extend(of_stream.iter().map(|&(name, value)| (name, value.to_owned())));
    settings
}

#[cfg(test)]
mod tests {
    use serde_json::Value;

    use super::*;

    #[derive(Deserialize)]
    struct Case {
        purpose: Stream,
        language: Option<Language>,
        removes_fillers: bool,
        settings: Value,
    }

    /// Written on 2026-12-17 by the code of the Mac app, at 54af548, when it still chose them itself. The app's tests and
    /// `transcript-bench` read this file too.
    const CASES: &str = include_str!("../../fixtures/scribe_session/cases.json");

    #[test]
    fn the_transcription_settings_are_those_the_mac_app_chose() {
        let cases: Vec<Case> = serde_json::from_str(CASES).unwrap();
        assert_eq!(cases.len(), 18);
        for case in cases {
            let found = settings(case.purpose, case.language, case.removes_fillers);
            assert_eq!(serde_json::to_value(found).unwrap(), case.settings);
        }
    }

    #[test]
    fn a_language_is_a_code() {
        for code in ["", "f", "français", "FR", "fr-FR", "f&", "fr&token=x"] {
            assert!(Language::try_from(code.to_owned()).is_err(), "{code:?}");
        }
    }
}
