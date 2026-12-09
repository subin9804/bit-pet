package io.bitpet.auth.controller;

import io.bitpet.auth.domain.AdminRole;
import io.bitpet.auth.dto.UserAdminResponse;
import io.bitpet.auth.jwt.AuthPrincipal;
import io.bitpet.auth.service.AdminGuard;
import io.bitpet.auth.service.UserAdminService;
import io.bitpet.common.response.ApiResponse;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.web.PageableDefault;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** 회원 관리 (읽기 전용, 2026-12-09). 🚨 URL 로 보호되지 않는다 — 메서드마다 가드. 이메일은 가린 값만 */
@Tag(name = "Admin - User", description = "회원 목록 — 읽기 전용")
@RestController
@RequestMapping("/api/v1/admin/users")
@RequiredArgsConstructor
public class UserAdminController {

    private final UserAdminService userAdminService;
    private final AdminGuard adminGuard;

    @Operation(summary = "회원 목록", description = "최근 가입 순. q: #번호 · 이메일(완전 일치) · 닉네임(부분 일치)")
    @GetMapping
    public ApiResponse<Page<UserAdminResponse>> list(@AuthenticationPrincipal AuthPrincipal principal,
                                                     @RequestParam(required = false) String q,
                                                     @RequestParam(defaultValue = "false") boolean withdrawn,
                                                     @PageableDefault(size = 20) Pageable pageable) {
        adminGuard.assertAnyRole(principal.userId(), AdminRole.SUPER_ADMIN, AdminRole.MODERATOR);
        return ApiResponse.ok(userAdminService.list(q, withdrawn, pageable));
    }
}
