package io.bitpet.pet.share.dto;

import jakarta.validation.constraints.NotNull;

public record AutoShareRequest(@NotNull Boolean enabled) {}
