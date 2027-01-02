import type { Recording } from './movie-source';

export type RankedMovie = Recording & { metric: string; score: number };

// A result can be replayed privately without publishing its controller file.
export function initialMovie(catalog: Recording[], preferred: string[]) {
  return preferred.find((id) => catalog.some((movie) => movie.id === id)) ?? catalog[0]?.id;
}

export function partner(catalog: RankedMovie[], movie: RankedMovie) {
  const others = catalog.filter((m) => movie.id !== m.id);
  return (
    others.find((m) => m.metric === movie.metric && m.score !== movie.score) ??
    others.find((m) => m.metric === movie.metric) ??
    others[0]
  );
}
