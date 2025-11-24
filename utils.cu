#include <stdio.h>
#include <stdint.h>
#include "utils.h"
#include <string.h>
#include <stdlib.h>
#include <cuda_runtime.h>

// CUDA sprintf alternative for nonce finding. Converts integer to its string representation. Returns string's length.
__device__ int intToString(uint64_t num, char* out) {
    if (num == 0) {
        out[0] = '0';
        out[1] = '\0';
        return 2;
    }

    int i = 0;
    while (num != 0) {
        int digit = num % 10;
        num /= 10;
        out[i++] = '0' + digit;
    }

    // Reverse the string
    for (int j = 0; j < i / 2; j++) {
        char temp = out[j];
        out[j] = out[i - j - 1];
        out[i - j - 1] = temp;
    }
    out[i] = '\0';
    return i;
}

// CUDA strlen implementation.
__host__ __device__ size_t d_strlen(const char *str) {
    size_t len = 0;
    while (str[len] != '\0') {
        len++;
    }
    return len;
}

// CUDA strcpy implementation.
__device__ void d_strcpy(char *dest, const char *src){
    int i = 0;
    while ((dest[i] = src[i]) != '\0') {
        i++;
    }
}

// CUDA strcat implementation.
__device__ void d_strcat(char *dest, const char *src){
    while (*dest != '\0') {
        dest++;
    }
    while (*src != '\0') {
        *dest = *src;
        dest++;
        src++;
    }
    *dest = '\0';
}

// Compute SHA256 and convert to hex
__host__ __device__ void apply_sha256(const BYTE *input, BYTE *output) {
    size_t input_length = d_strlen((const char *)input);
    SHA256_CTX ctx;
    BYTE buf[SHA256_BLOCK_SIZE];
    const char hex_chars[] = "0123456789abcdef";

    sha256_init(&ctx);
    sha256_update(&ctx, input, input_length);
    sha256_final(&ctx, buf);

    for (size_t i = 0; i < SHA256_BLOCK_SIZE; i++) {
        output[i * 2]     = hex_chars[(buf[i] >> 4) & 0x0F];  // High nibble
        output[i * 2 + 1] = hex_chars[buf[i] & 0x0F];         // Low nibble
    }
    output[SHA256_BLOCK_SIZE * 2] = '\0'; // Null-terminate
}

// Compare two hashes
__host__ __device__ int compare_hashes(BYTE* hash1, BYTE* hash2) {
    for (int i = 0; i < SHA256_HASH_SIZE; i++) {
        if (hash1[i] < hash2[i]) {
            return -1; // hash1 is lower
        } else if (hash1[i] > hash2[i]) {
            return 1; // hash2 is lower
        }
    }
    return 0; // hashes are equal
}

__global__ void hash_kernel(BYTE *transactions, int transaction_size, int n, BYTE (*hashes)[SHA256_HASH_SIZE]) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    if (idx < n) {
        apply_sha256(transactions + idx * transaction_size, hashes[idx]);
    }
}

__global__ void merge_kernel(BYTE (*hashes)[SHA256_HASH_SIZE], int n) {
    int idx = blockIdx.x * blockDim.x + threadIdx.x;
    BYTE combined[SHA256_HASH_SIZE * 2];

    if (idx < n/2) {
        d_strcpy((char*)combined, (char*)hashes[idx * 2]);
        d_strcat((char*)combined, (char*)hashes[idx * 2 + 1]);

        apply_sha256(combined, hashes[idx]);
    } else if (idx == n/2 && n % 2 == 1) {
        d_strcpy((char*)combined, (char*)hashes[n - 1]);
        d_strcat((char*)combined, (char*)hashes[n - 1]);

        apply_sha256(combined, hashes[idx]);
    }
}

// TODO 1: Implement this function in CUDA
void construct_merkle_root(int transaction_size, BYTE *transactions, int max_transactions_in_a_block, int n, BYTE merkle_root[SHA256_HASH_SIZE]) {
    BYTE (*hashes)[SHA256_HASH_SIZE];
    cudaMalloc((void **)&hashes, sizeof(BYTE) * SHA256_HASH_SIZE * max_transactions_in_a_block);

    BYTE *v_transactions;
    cudaMalloc((void **)&v_transactions, sizeof(BYTE) * transaction_size * max_transactions_in_a_block);
    cudaMemcpy(v_transactions, transactions, sizeof(BYTE) * transaction_size * max_transactions_in_a_block, cudaMemcpyHostToDevice);

    const size_t block_size = 256;
    size_t blocks_no = n / block_size;
    if (n % block_size) {
        ++blocks_no;
    }

    hash_kernel<<<blocks_no, block_size>>>(v_transactions, transaction_size, n, hashes);
    cudaDeviceSynchronize();

    while (n > 1) {
        size_t level_size;
        if (n % 2 == 0) {
            level_size = n / 2;
        } else {
            level_size = (n + 1) / 2;
        }
        blocks_no = level_size / block_size;
        if (level_size % block_size) {
            ++blocks_no;
        }
        merge_kernel<<<blocks_no, block_size>>>(hashes, n);
        cudaDeviceSynchronize();

        n = level_size;
    }

    cudaMemcpy(merkle_root, hashes[0], SHA256_HASH_SIZE, cudaMemcpyDeviceToHost);
    cudaFree(hashes);
    cudaFree(v_transactions);
}

__global__ void find_nonce_kernel(BYTE *difficulty, uint32_t batch_offset, uint32_t batch, const BYTE *block_content, size_t current_length, int *v_nonce_idx, uint32_t *valid_nonce) {
    uint32_t idx = blockIdx.x * blockDim.x + threadIdx.x;
    uint32_t b_idx = batch_offset + idx;

    if (idx < batch && *v_nonce_idx == INT_MAX) {

        char nonce_string[NONCE_SIZE];
        char block_content_copy[BLOCK_SIZE];
        BYTE block_hash_copy[SHA256_HASH_SIZE];

        for (int i = 0; i < BLOCK_SIZE; i++) {
            block_content_copy[i] = block_content[i];
        }
        intToString(b_idx, nonce_string);
        memcpy(block_content_copy + current_length, nonce_string, NONCE_SIZE);

        apply_sha256((const BYTE*)block_content_copy, block_hash_copy);

        if (compare_hashes((BYTE *)block_hash_copy, difficulty) <= 0) {
            int nonce_found = atomicMin(v_nonce_idx, idx);
            if (idx < nonce_found) {
                *valid_nonce = b_idx;
            }
        }
    }
}

// TODO 2: Implement this function in CUDA
int find_nonce(BYTE *difficulty, uint32_t max_nonce, BYTE *block_content, size_t current_length, BYTE *block_hash, uint32_t *valid_nonce) {
    BYTE *v_difficulty;
    cudaMalloc((void **)&v_difficulty, SHA256_HASH_SIZE);
    cudaMemcpy(v_difficulty, difficulty, SHA256_HASH_SIZE, cudaMemcpyHostToDevice);

    BYTE *v_block_content;
    cudaMalloc((void **)&v_block_content, BLOCK_SIZE);
    cudaMemcpy(v_block_content, block_content, BLOCK_SIZE, cudaMemcpyHostToDevice);

    int h_nonce_idx = INT_MAX;
    int *v_nonce_idx;
    cudaMalloc((void **)&v_nonce_idx, sizeof(int));
    cudaMemcpy(v_nonce_idx, &h_nonce_idx, sizeof(int), cudaMemcpyHostToDevice);

    uint32_t h_valid_nonce = INT_MAX;
    uint32_t *v_valid_nonce;
    cudaMalloc((void **)&v_valid_nonce, sizeof(uint32_t));
    cudaMemcpy(v_valid_nonce, &h_valid_nonce, sizeof(uint32_t), cudaMemcpyHostToDevice);

    const size_t block_size = 256;
    const size_t max_blocks = block_size * 64;
    const size_t batch_size = max_blocks * block_size;

    bool found = false;
    for (uint32_t batch = 0; batch < max_nonce; batch += batch_size) {
        uint32_t curr_batch = batch_size;
        if (batch + curr_batch > max_nonce) {
            curr_batch = max_nonce - batch;
        }
        size_t blocks_no = curr_batch / block_size;
        if (curr_batch % block_size) {
            ++blocks_no;
        }

        find_nonce_kernel<<<blocks_no, block_size>>>(v_difficulty, batch, curr_batch, v_block_content, current_length, v_nonce_idx, v_valid_nonce);
        cudaDeviceSynchronize();

        cudaMemcpy(&h_valid_nonce, v_valid_nonce, sizeof(uint32_t), cudaMemcpyDeviceToHost);
        if (h_valid_nonce != INT_MAX) {
            found = true;
            break;
        }
    }

    if (found) {
        *valid_nonce = h_valid_nonce;
        sprintf((char *)block_content + current_length, "%u", *valid_nonce);
        apply_sha256(block_content, block_hash);
    }


    cudaFree(v_difficulty);
    cudaFree(v_block_content);
    cudaFree(v_nonce_idx);
    cudaFree(v_valid_nonce);
    return found ? 0 : 1;
}

__global__ void dummy_kernel() {}

// Warm-up function
void warm_up_gpu() {
    BYTE *dummy_data;
    cudaMalloc((void **)&dummy_data, 256);
    dummy_kernel<<<1, 1>>>();
    cudaDeviceSynchronize();
    cudaFree(dummy_data);
}