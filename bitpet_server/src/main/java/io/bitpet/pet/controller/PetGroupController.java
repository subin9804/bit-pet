package io.bitpet.pet.controller;

import io.bitpet.auth.jwt.AuthPrincipal;
import io.bitpet.common.response.ApiResponse;
import io.bitpet.pet.dto.PetGroupAssignRequest;
import io.bitpet.pet.dto.PetGroupRequest;
import io.bitpet.pet.dto.PetGroupResponse;
import io.bitpet.pet.service.PetGroupService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@Tag(name = "PetGroup", description = "개체 그룹 — 사용자 지정 묶음 (사람마다 따로, 1개체 1그룹)")
@RestController
@RequiredArgsConstructor
public class PetGroupController {

    private final PetGroupService groupService;

    @Operation(summary = "내 그룹 목록 (그룹별 개체 수 포함)")
    @GetMapping("/api/v1/pet-groups")
    public ApiResponse<List<PetGroupResponse>> list(@AuthenticationPrincipal AuthPrincipal principal) {
        return ApiResponse.ok(groupService.list(principal.userId()));
    }

    @Operation(summary = "그룹 만들기")
    @PostMapping("/api/v1/pet-groups")
    @ResponseStatus(HttpStatus.CREATED)
    public ApiResponse<PetGroupResponse> create(@AuthenticationPrincipal AuthPrincipal principal,
                                                @Valid @RequestBody PetGroupRequest request) {
        return ApiResponse.ok(groupService.create(principal.userId(), request.name()));
    }

    @Operation(summary = "그룹 이름 바꾸기")
    @PatchMapping("/api/v1/pet-groups/{groupId}")
    public ApiResponse<PetGroupResponse> rename(@AuthenticationPrincipal AuthPrincipal principal,
                                                @PathVariable Long groupId,
                                                @Valid @RequestBody PetGroupRequest request) {
        return ApiResponse.ok(groupService.rename(principal.userId(), groupId, request.name()));
    }

    @Operation(summary = "그룹 삭제 — 든 개체는 그룹 없음으로")
    @DeleteMapping("/api/v1/pet-groups/{groupId}")
    public ApiResponse<Void> delete(@AuthenticationPrincipal AuthPrincipal principal,
                                    @PathVariable Long groupId) {
        groupService.delete(principal.userId(), groupId);
        return ApiResponse.ok();
    }

    @Operation(summary = "개체 그룹 지정 (groupId=null 이면 빼기). 공유받은 개체도 가능")
    @PutMapping("/api/v1/pets/{petId}/group")
    public ApiResponse<Void> assign(@AuthenticationPrincipal AuthPrincipal principal,
                                    @PathVariable Long petId,
                                    @RequestBody PetGroupAssignRequest request) {
        groupService.assign(principal.userId(), petId, request.groupId());
        return ApiResponse.ok();
    }
}
