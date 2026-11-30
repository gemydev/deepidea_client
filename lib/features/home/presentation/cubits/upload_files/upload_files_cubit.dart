import 'dart:io';

import 'package:remotely/core/error/failure.dart';
import 'package:remotely/core/helpers/snakbar_manager.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../data/models/responses/upload_files_response.dart';
import '../../../domain/use_cases/upload_file_use_case.dart';

part 'upload_files_state.dart';

class UploadFilesCubit extends Cubit<UploadFilesState> {
  UploadFilesCubit({required this.uploadFilesUseCase}) : super(UploadFilesInitial());

  final UploadFilesUseCase uploadFilesUseCase;

  final List<String> _uploadedFileNames = [];
  final List<List<int>> _uploadedFileIdsPerFile = [];

  List<String> get uploadedFileNames => List.unmodifiable(_uploadedFileNames);

  List<int> get uploadedFileIds =>
      _uploadedFileIdsPerFile.expand((ids) => ids).toList();

  Future<void> uploadFiles(File file) async {
    if (state is UploadFilesLoading) return;
    emit(UploadFilesLoading());

    final fileName = file.path.split(RegExp(r'[/\\]')).last;

    final eitherResult = await uploadFilesUseCase(file);

    eitherResult.fold(
      (failure) {
        if (failure is ServerFailure) {
          AppSnackBar.error(failure.message.toString());
        }
        emit(const UploadFilesError(message: 'فشل رفع الملف'));
      },
      (response) async {
        final ids = response.result;
        if (response.statusCode != 200 || ids == null || ids.isEmpty) {
          AppSnackBar.error(response.message ?? 'حدث خطأ ما أثناء الرفع');
          emit(const UploadFilesError(message: 'UploadFilesError'));
          emit(UploadFilesInitial());
          return;
        }

        _uploadedFileNames.add(fileName);
        _uploadedFileIdsPerFile.add(List<int>.of(ids));
        emit(UploadFilesLoaded(response: response));
      },
    );
  }

  void removeUploadedFileAt(int index) {
    if (index < 0 || index >= _uploadedFileNames.length) {
      return;
    }
    _uploadedFileNames.removeAt(index);
    _uploadedFileIdsPerFile.removeAt(index);
    emit(UploadFilesInitial());
  }

  void clearUploadedFiles() {
    _uploadedFileNames.clear();
    _uploadedFileIdsPerFile.clear();
    emit(UploadFilesInitial());
  }
}
