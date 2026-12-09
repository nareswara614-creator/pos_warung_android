import '../../db/app_database.dart';

class AiVisionService {
  final AppDatabase? db;
  final String? apiKey;
  final Uri? visionEndpoint;

  const AiVisionService({
    this.db,
    this.apiKey,
    this.visionEndpoint,
  });

  Future<String> scanLabel(String imagePath) async {
    return '';
  }
}
