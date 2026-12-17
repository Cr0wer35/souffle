import Foundation
import SouffleCore

/// Transcrit une source d'une réunion tant que son audio arrive (PCM 16 kHz mono 16 bits). Les positions rendues
/// comptent depuis le début de ce flux d'audio ; l'appelant les replace dans la réunion (`shifted(by:)`).
/// Le flux de sortie se termine quand l'audio se termine, ou lève une erreur quand la source est perdue pour de bon.
protocol MeetingTranscriber: Sendable {
    func outputs(audio: AsyncStream<Data>, source: TranscriptSource) -> AsyncThrowingStream<TranscriberOutput, Error>
}
