bool isManualVerificationVideoDurationAllowed(Duration value) =>
    value >= const Duration(seconds: 10) &&
    value <= const Duration(seconds: 30);
