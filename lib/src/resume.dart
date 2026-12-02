/// Connects [SuqoCheckout.resumeFromUrl] — callable from anywhere — to whichever checkout
/// screen is currently pushed, if one is.
///
/// Not exported from `suqo_checkout.dart`: a seam between two files in `src/`, never part of
/// the public API. Unlike the React Native SDK, this package has no always-mounted provider
/// to hold a handle on — `SuqoCheckout.open` pushes a new route per call — so a screen
/// registers itself here while it is the one pushed, and clears itself on the way out. At
/// most one is ever registered: [SuqoCheckout.open] does not let a second checkout screen
/// stack on the first.
typedef ResumeHandler = bool Function(String url);

/// The currently pushed checkout screen's resume handler, or null when none is pushed.
ResumeHandler? activeResumeHandler;
