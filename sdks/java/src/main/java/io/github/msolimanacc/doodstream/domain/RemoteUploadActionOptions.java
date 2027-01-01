package io.github.msolimanacc.doodstream.domain;

public record RemoteUploadActionOptions(
        boolean restartErrors,
        boolean clearErrors,
        boolean clearAll,
        String deleteCode
) {}
