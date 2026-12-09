import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/app_colors.dart';

/// Pagination **locale** (fenêtre + scroll infini) avec garde-fou de fin.
///
/// Règle d’or : dès que `shown >= total` **et** qu’il n’y a plus de remote
/// (`remoteHasMore == false` / `nextCursor == null`), on arrête le loader et
/// on ne rappelle plus [loadMore].
class LocalPaging {
  LocalPaging({this.pageSize = 40, this.animCap = 12}) {
    visibleCount.value = pageSize;
  }

  final int pageSize;

  /// Nombre max de lignes avec animation d’entrée.
  final int animCap;

  final visibleCount = 0.obs;
  final loadingMore = false.obs;

  /// `true` seulement tant que le serveur / hook remote a encore une page.
  /// Jamais déduit du seul fait que [loadMoreRemote] est non-null.
  final remoteHasMore = false.obs;

  /// Hook optionnel : charge une page serveur et renvoie `true` s’il reste du remote.
  Future<bool> Function()? loadMoreRemote;

  void reset({bool clearRemote = false}) {
    visibleCount.value = pageSize;
    if (clearRemote) remoteHasMore.value = false;
  }

  /// Tranche visible pour un `ListView` (lazy + paging).
  List<T> visibleOf<T>(List<T> all) {
    final n = visibleCount.value;
    if (all.length <= n) return all;
    return all.sublist(0, n);
  }

  /// Reste-t-il quelque chose à monter (local) ou à télécharger (remote) ?
  bool hasMore(int totalLocal) {
    if (visibleCount.value < totalLocal) return true;
    return remoteHasMore.value;
  }

  /// Élargit la fenêtre locale ; appelle [loadMoreRemote] si le filtre local est épuisé.
  Future<void> loadMore(int totalLocal) async {
    if (loadingMore.value) return;

    if (visibleCount.value < totalLocal) {
      loadingMore.value = true;
      try {
        // Laisse peindre le footer avant d’étendre (évite un micro-freeze ressenti).
        await Future<void>.delayed(Duration.zero);
        final next = visibleCount.value + pageSize;
        visibleCount.value = next > totalLocal ? totalLocal : next;
      } finally {
        loadingMore.value = false;
      }
      return;
    }

    // Fin de liste locale : ne plus rien faire sans remote réellement ouvert.
    if (!remoteHasMore.value) return;
    final remote = loadMoreRemote;
    if (remote == null) {
      remoteHasMore.value = false;
      return;
    }

    loadingMore.value = true;
    try {
      final more = await remote();
      remoteHasMore.value = more;
      if (more) {
        visibleCount.value = visibleCount.value + pageSize;
      }
    } catch (_) {
      // Erreur réseau : on coupe le remote pour éviter une boucle de footer.
      remoteHasMore.value = false;
      rethrow;
    } finally {
      loadingMore.value = false;
    }
  }
}

/// Pied de liste : spinner + déclenchement unique de [onLoadMore] si [hasMore].
///
/// Si `!hasMore && !loading`, renvoie [SizedBox.shrink] (pas de loader infini).
class PagedListFooter extends StatelessWidget {
  const PagedListFooter({
    super.key,
    required this.hasMore,
    required this.loading,
    required this.onLoadMore,
  });

  final bool hasMore;
  final bool loading;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    if (!hasMore && !loading) return const SizedBox.shrink();
    if (!loading && hasMore) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore());
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.forest,
          ),
        ),
      ),
    );
  }
}
