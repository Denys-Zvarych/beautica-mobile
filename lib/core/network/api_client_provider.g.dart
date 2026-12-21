// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_client_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the generated [AuthControllerApi] singleton.
///
/// Backed by the authenticated [dioProvider] Dio instance (which carries
/// the full interceptor chain) and the generated [standardSerializers] with
/// [StandardJsonPlugin] applied, so all JSON maps arrive/depart as plain
/// Dart maps with no built_value key prefixes.

@ProviderFor(authApi)
final authApiProvider = AuthApiProvider._();

/// Provides the generated [AuthControllerApi] singleton.
///
/// Backed by the authenticated [dioProvider] Dio instance (which carries
/// the full interceptor chain) and the generated [standardSerializers] with
/// [StandardJsonPlugin] applied, so all JSON maps arrive/depart as plain
/// Dart maps with no built_value key prefixes.

final class AuthApiProvider
    extends
        $FunctionalProvider<
          AuthControllerApi,
          AuthControllerApi,
          AuthControllerApi
        >
    with $Provider<AuthControllerApi> {
  /// Provides the generated [AuthControllerApi] singleton.
  ///
  /// Backed by the authenticated [dioProvider] Dio instance (which carries
  /// the full interceptor chain) and the generated [standardSerializers] with
  /// [StandardJsonPlugin] applied, so all JSON maps arrive/depart as plain
  /// Dart maps with no built_value key prefixes.
  AuthApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authApiHash();

  @$internal
  @override
  $ProviderElement<AuthControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AuthControllerApi create(Ref ref) {
    return authApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AuthControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AuthControllerApi>(value),
    );
  }
}

String _$authApiHash() => r'0f810d973d538c31f9fd0faa2d3b6bda20423c1b';

/// M515 (B514) — `POST /auth/register/phone/otp/{send,verify}`.

@ProviderFor(registrationPhoneApi)
final registrationPhoneApiProvider = RegistrationPhoneApiProvider._();

/// M515 (B514) — `POST /auth/register/phone/otp/{send,verify}`.

final class RegistrationPhoneApiProvider
    extends
        $FunctionalProvider<
          RegistrationPhoneControllerApi,
          RegistrationPhoneControllerApi,
          RegistrationPhoneControllerApi
        >
    with $Provider<RegistrationPhoneControllerApi> {
  /// M515 (B514) — `POST /auth/register/phone/otp/{send,verify}`.
  RegistrationPhoneApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'registrationPhoneApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$registrationPhoneApiHash();

  @$internal
  @override
  $ProviderElement<RegistrationPhoneControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  RegistrationPhoneControllerApi create(Ref ref) {
    return registrationPhoneApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RegistrationPhoneControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RegistrationPhoneControllerApi>(
        value,
      ),
    );
  }
}

String _$registrationPhoneApiHash() =>
    r'60f5dcd4a59d52be0fde3a6d5baa1e7dcc99308c';

/// Phase 676 (B672) — `POST /auth/social/{google,register,link-login}`. Public
/// routes (`kAuthPaths`): no Bearer, no refresh on a 401.

@ProviderFor(socialSignInApi)
final socialSignInApiProvider = SocialSignInApiProvider._();

/// Phase 676 (B672) — `POST /auth/social/{google,register,link-login}`. Public
/// routes (`kAuthPaths`): no Bearer, no refresh on a 401.

final class SocialSignInApiProvider
    extends
        $FunctionalProvider<SocialSignInApi, SocialSignInApi, SocialSignInApi>
    with $Provider<SocialSignInApi> {
  /// Phase 676 (B672) — `POST /auth/social/{google,register,link-login}`. Public
  /// routes (`kAuthPaths`): no Bearer, no refresh on a 401.
  SocialSignInApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'socialSignInApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$socialSignInApiHash();

  @$internal
  @override
  $ProviderElement<SocialSignInApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SocialSignInApi create(Ref ref) {
    return socialSignInApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SocialSignInApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SocialSignInApi>(value),
    );
  }
}

String _$socialSignInApiHash() => r'd94c291dd87349ca27becd6b6349b2142b515092';

/// Phase 677 (B673) — `GET|POST /users/me/identities/**` (list, link Google,
/// unlink). Authenticated routes: Bearer + refresh like every other call.

@ProviderFor(signInMethodsApi)
final signInMethodsApiProvider = SignInMethodsApiProvider._();

/// Phase 677 (B673) — `GET|POST /users/me/identities/**` (list, link Google,
/// unlink). Authenticated routes: Bearer + refresh like every other call.

final class SignInMethodsApiProvider
    extends
        $FunctionalProvider<
          SignInMethodsApi,
          SignInMethodsApi,
          SignInMethodsApi
        >
    with $Provider<SignInMethodsApi> {
  /// Phase 677 (B673) — `GET|POST /users/me/identities/**` (list, link Google,
  /// unlink). Authenticated routes: Bearer + refresh like every other call.
  SignInMethodsApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'signInMethodsApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$signInMethodsApiHash();

  @$internal
  @override
  $ProviderElement<SignInMethodsApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SignInMethodsApi create(Ref ref) {
    return signInMethodsApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SignInMethodsApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SignInMethodsApi>(value),
    );
  }
}

String _$signInMethodsApiHash() => r'5e7a6674400cbd4a6dd5a45903b2849cc090e10b';

/// M517 (B516) — `POST /users/me/phone/otp/{send,verify}` and
/// `POST /users/me/email/{request-code,verify}`.

@ProviderFor(userContactApi)
final userContactApiProvider = UserContactApiProvider._();

/// M517 (B516) — `POST /users/me/phone/otp/{send,verify}` and
/// `POST /users/me/email/{request-code,verify}`.

final class UserContactApiProvider
    extends
        $FunctionalProvider<
          UserContactControllerApi,
          UserContactControllerApi,
          UserContactControllerApi
        >
    with $Provider<UserContactControllerApi> {
  /// M517 (B516) — `POST /users/me/phone/otp/{send,verify}` and
  /// `POST /users/me/email/{request-code,verify}`.
  UserContactApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'userContactApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$userContactApiHash();

  @$internal
  @override
  $ProviderElement<UserContactControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  UserContactControllerApi create(Ref ref) {
    return userContactApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UserContactControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UserContactControllerApi>(value),
    );
  }
}

String _$userContactApiHash() => r'737728d0302a4cc5c6b9d3b8837309ae9b0dd42c';

/// Provides the generated [UserControllerApi] singleton.
///
/// Same Dio instance and serializers as [authApiProvider].

@ProviderFor(userApi)
final userApiProvider = UserApiProvider._();

/// Provides the generated [UserControllerApi] singleton.
///
/// Same Dio instance and serializers as [authApiProvider].

final class UserApiProvider
    extends
        $FunctionalProvider<
          UserControllerApi,
          UserControllerApi,
          UserControllerApi
        >
    with $Provider<UserControllerApi> {
  /// Provides the generated [UserControllerApi] singleton.
  ///
  /// Same Dio instance and serializers as [authApiProvider].
  UserApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'userApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$userApiHash();

  @$internal
  @override
  $ProviderElement<UserControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  UserControllerApi create(Ref ref) {
    return userApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UserControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UserControllerApi>(value),
    );
  }
}

String _$userApiHash() => r'46ce080c703ee972e4052065d04903c017e124be';

/// Provides the generated [MasterControllerApi] singleton.
///
/// Used by [HttpMasterRepository.getMyProfile] to fetch master profile data
/// via `GET /masters/{masterId}`. Same Dio instance and serializers as the
/// other API providers in this file.

@ProviderFor(masterApi)
final masterApiProvider = MasterApiProvider._();

/// Provides the generated [MasterControllerApi] singleton.
///
/// Used by [HttpMasterRepository.getMyProfile] to fetch master profile data
/// via `GET /masters/{masterId}`. Same Dio instance and serializers as the
/// other API providers in this file.

final class MasterApiProvider
    extends
        $FunctionalProvider<
          MasterControllerApi,
          MasterControllerApi,
          MasterControllerApi
        >
    with $Provider<MasterControllerApi> {
  /// Provides the generated [MasterControllerApi] singleton.
  ///
  /// Used by [HttpMasterRepository.getMyProfile] to fetch master profile data
  /// via `GET /masters/{masterId}`. Same Dio instance and serializers as the
  /// other API providers in this file.
  MasterApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'masterApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$masterApiHash();

  @$internal
  @override
  $ProviderElement<MasterControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  MasterControllerApi create(Ref ref) {
    return masterApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MasterControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MasterControllerApi>(value),
    );
  }
}

String _$masterApiHash() => r'a65eae8f063767751d1fc49a0c9dbc1d679f3fc7';

/// Provides the generated [ClientControllerApi] singleton.
///
/// Used by `HttpPassportRepository.getMyPassport` to fetch the CLIENT's derived
/// beauty passport via `GET /clients/me/passport`. Same Dio instance and
/// serializers as the other API providers in this file.

@ProviderFor(clientApi)
final clientApiProvider = ClientApiProvider._();

/// Provides the generated [ClientControllerApi] singleton.
///
/// Used by `HttpPassportRepository.getMyPassport` to fetch the CLIENT's derived
/// beauty passport via `GET /clients/me/passport`. Same Dio instance and
/// serializers as the other API providers in this file.

final class ClientApiProvider
    extends
        $FunctionalProvider<
          ClientControllerApi,
          ClientControllerApi,
          ClientControllerApi
        >
    with $Provider<ClientControllerApi> {
  /// Provides the generated [ClientControllerApi] singleton.
  ///
  /// Used by `HttpPassportRepository.getMyPassport` to fetch the CLIENT's derived
  /// beauty passport via `GET /clients/me/passport`. Same Dio instance and
  /// serializers as the other API providers in this file.
  ClientApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clientApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clientApiHash();

  @$internal
  @override
  $ProviderElement<ClientControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ClientControllerApi create(Ref ref) {
    return clientApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClientControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClientControllerApi>(value),
    );
  }
}

String _$clientApiHash() => r'6fdea0c0085efe957619439b4a991d045a41bc24';

/// Provides the generated [NotificationsApi] singleton (phase 359) for the
/// in-app notification feed. The generated enums carry an
/// `unknown_default_open_api` fallback, so `standardSerializers` already
/// tolerates a new backend `type` / `kind`.

@ProviderFor(notificationsApi)
final notificationsApiProvider = NotificationsApiProvider._();

/// Provides the generated [NotificationsApi] singleton (phase 359) for the
/// in-app notification feed. The generated enums carry an
/// `unknown_default_open_api` fallback, so `standardSerializers` already
/// tolerates a new backend `type` / `kind`.

final class NotificationsApiProvider
    extends
        $FunctionalProvider<
          NotificationsApi,
          NotificationsApi,
          NotificationsApi
        >
    with $Provider<NotificationsApi> {
  /// Provides the generated [NotificationsApi] singleton (phase 359) for the
  /// in-app notification feed. The generated enums carry an
  /// `unknown_default_open_api` fallback, so `standardSerializers` already
  /// tolerates a new backend `type` / `kind`.
  NotificationsApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'notificationsApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$notificationsApiHash();

  @$internal
  @override
  $ProviderElement<NotificationsApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NotificationsApi create(Ref ref) {
    return notificationsApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NotificationsApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NotificationsApi>(value),
    );
  }
}

String _$notificationsApiHash() => r'38cafd0a0e4b5268675f5e1f3bd94b1ccb3c6362';

/// Provides the generated [DeviceControllerApi] singleton (phase 067) for FCM
/// token registration (`POST` / `DELETE /devices/token`).

@ProviderFor(deviceApi)
final deviceApiProvider = DeviceApiProvider._();

/// Provides the generated [DeviceControllerApi] singleton (phase 067) for FCM
/// token registration (`POST` / `DELETE /devices/token`).

final class DeviceApiProvider
    extends
        $FunctionalProvider<
          DeviceControllerApi,
          DeviceControllerApi,
          DeviceControllerApi
        >
    with $Provider<DeviceControllerApi> {
  /// Provides the generated [DeviceControllerApi] singleton (phase 067) for FCM
  /// token registration (`POST` / `DELETE /devices/token`).
  DeviceApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceApiHash();

  @$internal
  @override
  $ProviderElement<DeviceControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DeviceControllerApi create(Ref ref) {
    return deviceApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DeviceControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DeviceControllerApi>(value),
    );
  }
}

String _$deviceApiHash() => r'3f4cfd4fce4dfc4d8de2c2f70e78186f0e4b367a';

/// Provides the generated [BookingLinksApi] singleton (phase 413) for
/// `GET /booking-links/mine` — the caller's shareable public booking links.

@ProviderFor(bookingLinksApi)
final bookingLinksApiProvider = BookingLinksApiProvider._();

/// Provides the generated [BookingLinksApi] singleton (phase 413) for
/// `GET /booking-links/mine` — the caller's shareable public booking links.

final class BookingLinksApiProvider
    extends
        $FunctionalProvider<BookingLinksApi, BookingLinksApi, BookingLinksApi>
    with $Provider<BookingLinksApi> {
  /// Provides the generated [BookingLinksApi] singleton (phase 413) for
  /// `GET /booking-links/mine` — the caller's shareable public booking links.
  BookingLinksApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'bookingLinksApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$bookingLinksApiHash();

  @$internal
  @override
  $ProviderElement<BookingLinksApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  BookingLinksApi create(Ref ref) {
    return bookingLinksApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BookingLinksApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BookingLinksApi>(value),
    );
  }
}

String _$bookingLinksApiHash() => r'2c0df04ea769c9b95c70c24b15dda6e4622bfef4';

/// Provides the generated [PublicBookingControllerApi] (phase 608) for the
/// «Вільні години» card: the master's own public link endpoints
/// (`GET /book/{slug}/info`, `/availability`, `/bookable-days`), so every time
/// on the card is one the link itself offers.

@ProviderFor(publicBookingApi)
final publicBookingApiProvider = PublicBookingApiProvider._();

/// Provides the generated [PublicBookingControllerApi] (phase 608) for the
/// «Вільні години» card: the master's own public link endpoints
/// (`GET /book/{slug}/info`, `/availability`, `/bookable-days`), so every time
/// on the card is one the link itself offers.

final class PublicBookingApiProvider
    extends
        $FunctionalProvider<
          PublicBookingControllerApi,
          PublicBookingControllerApi,
          PublicBookingControllerApi
        >
    with $Provider<PublicBookingControllerApi> {
  /// Provides the generated [PublicBookingControllerApi] (phase 608) for the
  /// «Вільні години» card: the master's own public link endpoints
  /// (`GET /book/{slug}/info`, `/availability`, `/bookable-days`), so every time
  /// on the card is one the link itself offers.
  PublicBookingApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'publicBookingApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$publicBookingApiHash();

  @$internal
  @override
  $ProviderElement<PublicBookingControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PublicBookingControllerApi create(Ref ref) {
    return publicBookingApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PublicBookingControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PublicBookingControllerApi>(value),
    );
  }
}

String _$publicBookingApiHash() => r'068cff8605858c474d50fe6f8a99c41317066ac4';

/// Provides the generated [PublicSalonBookingControllerApi] (phase 610): the
/// salon page's per-master `availability` and `bookable-days`, so a salon
/// master's «Вільні години» card shows only times the salon link offers.

@ProviderFor(publicSalonBookingApi)
final publicSalonBookingApiProvider = PublicSalonBookingApiProvider._();

/// Provides the generated [PublicSalonBookingControllerApi] (phase 610): the
/// salon page's per-master `availability` and `bookable-days`, so a salon
/// master's «Вільні години» card shows only times the salon link offers.

final class PublicSalonBookingApiProvider
    extends
        $FunctionalProvider<
          PublicSalonBookingControllerApi,
          PublicSalonBookingControllerApi,
          PublicSalonBookingControllerApi
        >
    with $Provider<PublicSalonBookingControllerApi> {
  /// Provides the generated [PublicSalonBookingControllerApi] (phase 610): the
  /// salon page's per-master `availability` and `bookable-days`, so a salon
  /// master's «Вільні години» card shows only times the salon link offers.
  PublicSalonBookingApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'publicSalonBookingApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$publicSalonBookingApiHash();

  @$internal
  @override
  $ProviderElement<PublicSalonBookingControllerApi> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PublicSalonBookingControllerApi create(Ref ref) {
    return publicSalonBookingApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PublicSalonBookingControllerApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PublicSalonBookingControllerApi>(
        value,
      ),
    );
  }
}

String _$publicSalonBookingApiHash() =>
    r'57f966d4b226455960142621397eb9b3de5b43eb';

/// Provides the generated [AppConfigApi] (phase 438) for the forced-update
/// gate's `GET /api/v1/app/config`.
///
/// A [Dio.clone] of the main [dioProvider] instance: it SHARES the cert-pinned
/// `httpClientAdapter` and the interceptor chain (so `X-Request-Id` /
/// `X-App-Version` ride along), and only shortens the connect / receive
/// timeouts to [kAppConfigTimeout]. Never a second unpinned client.

@ProviderFor(appConfigApi)
final appConfigApiProvider = AppConfigApiProvider._();

/// Provides the generated [AppConfigApi] (phase 438) for the forced-update
/// gate's `GET /api/v1/app/config`.
///
/// A [Dio.clone] of the main [dioProvider] instance: it SHARES the cert-pinned
/// `httpClientAdapter` and the interceptor chain (so `X-Request-Id` /
/// `X-App-Version` ride along), and only shortens the connect / receive
/// timeouts to [kAppConfigTimeout]. Never a second unpinned client.

final class AppConfigApiProvider
    extends $FunctionalProvider<AppConfigApi, AppConfigApi, AppConfigApi>
    with $Provider<AppConfigApi> {
  /// Provides the generated [AppConfigApi] (phase 438) for the forced-update
  /// gate's `GET /api/v1/app/config`.
  ///
  /// A [Dio.clone] of the main [dioProvider] instance: it SHARES the cert-pinned
  /// `httpClientAdapter` and the interceptor chain (so `X-Request-Id` /
  /// `X-App-Version` ride along), and only shortens the connect / receive
  /// timeouts to [kAppConfigTimeout]. Never a second unpinned client.
  AppConfigApiProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appConfigApiProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appConfigApiHash();

  @$internal
  @override
  $ProviderElement<AppConfigApi> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppConfigApi create(Ref ref) {
    return appConfigApi(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppConfigApi value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppConfigApi>(value),
    );
  }
}

String _$appConfigApiHash() => r'40a544d9316f3301e6b9a80fe880a4ba51447c65';
