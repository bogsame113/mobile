import 'package:flutter_bloc/flutter_bloc.dart';
import 'registration_event.dart';
import 'registration_state.dart';
import '../../../data/repositories/registration_repository.dart';

class RegistrationBloc extends Bloc<RegistrationEvent, RegistrationState> {
  final RegistrationRepository _registrationRepository;

  RegistrationBloc({required RegistrationRepository registrationRepository})
    : _registrationRepository = registrationRepository,
      super(RegistrationInitialState()) {
    on<RegistrationSubmitEvent>(_onSubmit);
    on<RegistrationResetEvent>(_onReset);
  }

  Future<void> _onSubmit(RegistrationSubmitEvent event, Emitter<RegistrationState> emit) async {
    if (state is RegistrationLoadingState) return;
    emit(RegistrationLoadingState());
    try {
      final success = await _registrationRepository.register(
        firstName: event.firstName,
        lastName: event.lastName,
        birthdate: event.birthDate,
        gender: event.gender,
        email: event.email,
        password: event.password,
        termsAccepted: event.termsAccepted,
        termsVersion: event.termsVersion,
        privacyVersion: event.privacyVersion,
        inviteToken: event.inviteToken,
        claimToken: event.claimToken,
      );

      if (success) {
        emit(const RegistrationSuccessState());
      } else {
        // This branch should not be reached normally
        emit(const RegistrationErrorState(message: 'Registration failed'));
      }
    } on RegistrationClaimRejectedException {
      emit(
        const RegistrationErrorState(
          message:
              'Your email verification has expired or was already used. Please verify your email again.',
          claimRejected: true,
        ),
      );
    } catch (e) {
      // Log the exact error we received

      // Simply pass the error message directly - the repository should have already extracted it
      final String errorMessage = e.toString();

      emit(RegistrationErrorState(message: errorMessage));
    }
  }

  void _onReset(RegistrationResetEvent event, Emitter<RegistrationState> emit) {
    emit(RegistrationInitialState());
  }
}
