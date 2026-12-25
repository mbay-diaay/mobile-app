import 'dart:io';

/// Hôte réel du processus. Les tests widget forcent souvent
/// [defaultTargetPlatform] à Android : on ne s'en sert pas ici.
bool get hostIsMacOS => Platform.isMacOS;
