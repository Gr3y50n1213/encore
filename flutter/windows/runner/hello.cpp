#include "hello.h"

#include <unknwn.h>

#include <userconsentverifierinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

using winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Foundation::IAsyncOperation;
using winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult;
using winrt::Windows::Security::Credentials::UI::UserConsentVerifier;
using winrt::Windows::Security::Credentials::UI::
    UserConsentVerifierAvailability;

void CheckHello(HWND window, UINT message) {
  try {
    auto asked = UserConsentVerifier::CheckAvailabilityAsync();
    asked.Completed([window, message](auto const& done, AsyncStatus status) {
      const bool there =
          status == AsyncStatus::Completed &&
          done.GetResults() == UserConsentVerifierAvailability::Available;
      ::PostMessageW(window, message, there ? 1 : 0, 0);
    });
  } catch (winrt::hresult_error const&) {
    ::PostMessageW(window, message, 0, 0);
  }
}

void AskHello(HWND window, const std::wstring& words, UINT message) {
  try {
    auto interop = winrt::get_activation_factory<UserConsentVerifier,
                                                 IUserConsentVerifierInterop>();
    const winrt::hstring text{words};
    auto asked =
        winrt::capture<IAsyncOperation<UserConsentVerificationResult>>(
            interop,
            &IUserConsentVerifierInterop::RequestVerificationForWindowAsync,
            window, static_cast<HSTRING>(winrt::get_abi(text)));
    asked.Completed([window, message](auto const& done, AsyncStatus status) {
      const bool passed =
          status == AsyncStatus::Completed &&
          done.GetResults() == UserConsentVerificationResult::Verified;
      ::PostMessageW(window, message, passed ? 1 : 0, 0);
    });
  } catch (winrt::hresult_error const&) {
    ::PostMessageW(window, message, 0, 0);
  }
}
