import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../domain/entities/support_channel.dart';
import '../../domain/repositories/support_repository.dart';

/// Channels the support page renders. Loaded imperatively by
/// [SupportCubit.load] so the page never reads a repository in build
/// (P2-23, MW-4 guardrail).
final class SupportState extends Equatable {
  const SupportState(this.channels);

  final List<SupportChannel> channels;

  @override
  List<Object?> get props => [channels];
}

/// Owns the support-channel read (P2-23): the page subscribes to
/// [state] instead of calling `SupportRepository.getChannels()`
/// synchronously inside `build`.
final class SupportCubit extends Cubit<SupportState> {
  SupportCubit(this._repository) : super(const SupportState([]));

  final SupportRepository _repository;

  void load() => emit(SupportState(_repository.getChannels()));
}
