import '../../db/app_database.dart';

class AiVisionService {
  final AppDatabase? db;
  final String? apiKey;

  const AiVisionService({this.db, this.apiKey});

  Future<String> scanLabel(String imagePath) async {
    return '';
  }
}
