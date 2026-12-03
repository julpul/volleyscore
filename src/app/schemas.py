"""Request and response shapes (validated by Pydantic)."""

from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, computed_field, model_validator


class MatchIn(BaseModel):
    home_team: str = Field(min_length=1, max_length=100)
    away_team: str = Field(min_length=1, max_length=100)
    home_sets: int = Field(ge=0, le=3)
    away_sets: int = Field(ge=0, le=3)

    @model_validator(mode="after")
    def check_result(self) -> "MatchIn":
        if self.home_team.strip().lower() == self.away_team.strip().lower():
            raise ValueError("a team cannot play against itself")
        # Indoor volleyball is best of five: the winner takes exactly 3 sets.
        if max(self.home_sets, self.away_sets) != 3 or self.home_sets == self.away_sets:
            raise ValueError("best of five: exactly one team must win 3 sets")
        return self


class MatchOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    home_team: str
    away_team: str
    home_sets: int
    away_sets: int
    played_at: datetime

    @computed_field
    @property
    def winner(self) -> str:
        return self.home_team if self.home_sets > self.away_sets else self.away_team


class StatsOut(BaseModel):
    matches: int
    home_wins: int
    away_wins: int
