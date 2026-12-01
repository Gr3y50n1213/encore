#include "hello.h"

#include <unknwn.h>

#include <userconsentverifierinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

// Aliases, not using declarations: the interop header brings the ABI's own names
// of the same types into reach.
namespace foundation = winrt::Windows::Foundation;
namespace credentials = winrt::Windows::Security::Credentials::UI;

void CheckHello(HWND window, UINT message) {
  try {
    auto asked = credentials::UserConsentVerifier::CheckAvailabilityAsync();
    asked.Completed([window, message](auto const& done,
                                       foundation::AsyncStatus status) {
      const bool there =
          status == foundation::AsyncStatus::Completed &&
          done.GetResults() ==
              credentials::UserConsentVerifierAvailability::Available;
      ::PostMessageW(window, message, there ? 1 : 0, 0);
    });
  } catch (winrt::hresult_error const&) {
    ::PostMessageW(window, message, 0, 0);
  }
}

void AskHello(HWND window, const std::wstring& words, UINT message) {
  try {
    auto interop =
        winrt::get_activation_factory<credentials::UserConsentVerifier,
                                      ::IUserConsentVerifierInterop>();
    const winrt::hstring text{words};
    auto asked = winrt::capture<foundation::IAsyncOperation<
        credentials::UserConsentVerificationResult>>(
        interop,
        &::IUserConsentVerifierInterop::RequestVerificationForWindowAsync,
        window, static_cast<HSTRING>(winrt::get_abi(text)));
    asked.Completed([window, message](auto const& done,
                                       foundation::AsyncStatus status) {
      const bool passed =
          status == foundation::AsyncStatus::Completed &&
          done.GetResults() ==
              credentials::UserConsentVerificationResult::Verified;
      ::PostMessageW(window, message, passed ? 1 : 0, 0);
    });
  } catch (winrt::hresult_error const&) {
    ::PostMessageW(window, message, 0, 0);
  }
}
